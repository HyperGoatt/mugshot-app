#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialDeviceReaderTests {
    private actor PublicSamples {
        private(set) var requests = [[SocialReadingInput]]()
        func receive(_ values: [SocialReadingInput]) { requests.append(values) }
    }

    @Test func evidenceIsCollectedOnlyAfterAFinalVerifiedReadWithAnActiveOwner() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let owner = "user." + UUID().uuidString
        try inbox.activate(owner)
        let publicPost = try tiktok()
        let link = try #require(SocialPostLink(source))
        let sink = PublicSamples()
        let deliver: SocialDeviceReader.EvidenceDelivery = { values, _ in await sink.receive(values) }
        let reader = SocialDeviceReader(load: { _ in publicPost }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 18, text: "1 tsp honey")],
                  images: [18: Data([1])], framesDecoded: 2)
        })
        let preview = try await reader.read(link, owner: owner, inbox: inbox, finalOnly: false, evidence: deliver)
        #expect(preview.stage == .caption)
        let early = await sink.requests
        #expect(early.isEmpty)
        _ = try await reader.read(link, owner: owner, inbox: inbox, finalOnly: true, evidence: deliver)
        let finished = await sink.requests
        #expect(finished.count == 1)
        let inputs = try #require(finished.first)
        #expect(inputs.contains { $0.kind == "caption" && $0.text == publicPost.caption })
        #expect(inputs.contains { $0.kind == "frame" && $0.position == 18 && $0.jpeg == Data([1]) })
        let withdrawal = "Please keep this location private."
        for channel in [SocialEvidence.Channel.spoken, .noticeOnly] {
            let privacy = SocialDeviceReader(load: { _ in publicPost }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 5, text: withdrawal, channel: channel)],
                      images: [5: Data([2])], framesDecoded: 2)
            })
            _ = try await privacy.read(link, owner: owner, inbox: inbox, finalOnly: true, evidence: deliver)
        }
        let host = SocialHostEvidence(caption: withdrawal, evidence: [], incomplete: false)
        for hostOnly in [true, false] {
            let sender = SocialDeviceReader(load: { _ in publicPost }, host: hostOnly ? host : nil,
                                            senderRejections: .init(recipes: !hostOnly), inspect: { _ in
                .init(images: [5: Data([2])], framesDecoded: 2)
            })
            _ = try await sender.read(link, owner: owner, inbox: inbox, finalOnly: true, evidence: deliver)
        }
        let switched = SocialDeviceReader(load: { _ in publicPost }, inspect: { _ in
            try inbox.activate("guest")
            return .init(images: [5: Data([2])], framesDecoded: 2)
        })
        await #expect(throws: RecipeImportError.changedAccount) {
            try await switched.read(link, owner: owner, inbox: inbox, finalOnly: true, evidence: deliver)
        }
        let native = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, evidence: deliver)
        let receipt = SocialImportEvidence(native)
        #expect(receipt.channels?.contains("frame") == true)
        #expect(receipt.channels?.contains("caption") == true)
        #expect(receipt.channels?.contains("speech") == false && receipt.packetProof == nil)
        #expect(!receipt.summary.contains("honey"))
        let after = await sink.requests
        #expect(after.count == 1)
    }

    @Test func unrelatedFramesCannotSilenceVisitsFromAnotherChannel() {
        let title = "An evening with friends."
        let frames = (0..<65).map { SocialEvidence(kind: .frame, position: $0, text: "Train window \($0)") }
        let visits = [SocialEvidence(kind: .speech, position: 14, text: "We visited Garden Hill Cafe."),
                      SocialEvidence(kind: .speech, position: 36, text: "Our next stop is White Elm Roasters.")]
        for noise in [[], frames] {
            for timed in [false, true] {
                func tour(_ words: [SocialEvidence]) -> Bool {
                    let inputs = SocialPostEvidence(caption: title, media: noise + (timed ? [] : words),
                                                    cues: timed ? words : [])
                    return SocialVenueTimeline.isTour(title, inputs)
                }
                #expect(tour(visits))
                #expect(!tour([visits[0], .init(kind: .speech, position: 36,
                                                text: "Our next stop is a railway museum.")]))
                #expect(!tour([visits[0], .init(kind: .speech, position: 36,
                                                text: "We skipped White Elm Roasters.")]))
            }
        }
    }

    @MainActor
    @Test func aCorrectionIsNotTheTitleOrAnIngredientOfTheCardItChanges() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let card = "Forest Latte\n50 ml espresso\n2 tbsp maple syrup\n130 ml milk\nStir until smooth."
        for note in ["The correct amount of maple syrup is 4 tbsp.", "Correction for the maple syrup. The recipe needs 4 tbsp.",
                     "The measurement for maple syrup on the card should read 4 tbsp."] {
            let posts = [(try tiktok(["desc": note]), source), (try instagram(["caption": ["text": note]]), reel)]
            for (post, url) in posts {
                let link = try #require(SocialPostLink(url))
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [.init(kind: .frame, position: 2, text: card)], framesDecoded: 3)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let ticket = SocialTicket(owner: "guest", source: url, findings: read.findings)
                let serving = try #require(ticket.findings.recipes.first)
                #expect(serving.drink.name == "Forest Latte")
                #expect(serving.drink.items.map(\.name) == ["espresso", "maple syrup", "milk"])
                #expect(serving.drink.items.map(\.quantity) == ["50 ml", "2 tbsp", "130 ml"])
                #expect(serving.warnings.contains { $0.contains("2 tbsp") && $0.contains("4 tbsp") })
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                #expect(ticket.selectedIDs.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
                var pending = ticket
                pending.confirm(.whenReady)
                pending.minimize()
                let restored = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(pending))
                let draft = try #require(restored.findings.recipes.first)
                #expect(restored.valid && restored.selectedIDs.isEmpty && restored.readyIDs(automatic: true).isEmpty)
                #expect(draft.warnings == serving.warnings && draft.drink == serving.drink)
            }
        }
    }

    @Test func aReplacementNeedsACompleteStatementAboutTheIdentityOfTheShop() {
        let old = "Riverbloom Cafe"
        let new = "Pebble Bridge Coffee"
        for notice in ["Correction: \(old) should be \(new). We visited \(new) in Little Brook.",
                       "Correction: \(old) should be Pebble Bridge Cafe.",
                       "We did not visit \(old), we visited \(new) in Little Brook.",
                       "We never visited \(old) but went to \(new).",
                       "The tag for \(old) is wrong. We visited \(new) in Little Brook."] {
            let read = SocialReader.rejections("A day out.", [.init(kind: .speech, position: 12, text: notice)],
                                               taggedBusiness: old)
            #expect(read.excludes(old), "\(notice)")
            #expect(!read.cafes && !read.excludes(new))
            #expect(!read.excludesDrink(old) && !read.excludes("North " + old))
        }
        for other in ["The phone number for \(old) is wrong.",
                      "We had planned to visit \(new) but went to \(old).",
                      "Correction: \(old) should be open at noon.",
                      "Correction: \(old) should be Honey Almond Coffee.",
                      "The tag for \(old) is wrong. We visited \(old) in Little Brook.",
                      "Correction: The tag for the grinder is wrong.",
                      "What if we did not visit \(old), but visited \(new)?",
                      "The owner asked:\nCorrection: \(old) should be \(new).",
                      "Correction: \(old) should be \(new)?",
                      "Correction: \(old) should be \(old) North."] {
            let rejected = SocialReader.rejections(other, [], taggedBusiness: old)
            #expect(!rejected.excludes(old), "\(other)")
        }
    }

    @MainActor
    @Test func missingSoundCannotPreselectAWrittenServing() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let recipe = "Recipe: Orchard Tea\n180 ml black tea\n2 tsp apple syrup\nStir well."
        for (post, url) in [(try tiktok(["desc": recipe]), source), (try instagram(["caption": ["text": recipe]]), reel)] {
            let link = try #require(SocialPostLink(url))
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                .init(framesDecoded: 3, speechUnavailable: true)
            })
            let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.stage == .frames && checked.findings.incomplete)
            let initial = SocialTicket(owner: "guest", source: url, findings: preview.findings)
            var merged = initial
            merged.checkVideo(checked, against: initial)
            var deferred = initial
            deferred.media = .preview
            deferred.confirm(.whenReady)
            deferred.finishPost(checked.findings, rejected: checked.rejected)
            let fresh = SocialTicket(owner: "guest", source: url, findings: checked.findings)
            for var ticket in [fresh, merged, deferred] {
                #expect(ticket.findings.recipes.count == 1)
                let row = try #require(ticket.findings.recipes.first)
                #expect(row.drink.items.count == 2)
                #expect(ticket.selectedIDs.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
                #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                ticket.confirm(.whenReady)
                ticket.minimize()
                let reopened = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
                #expect(reopened.valid && reopened.selectedIDs.isEmpty)
                ticket.reviewed.insert(row.id)
                #expect(ticket.selectedIDs == [row.id])
            }
        }
    }

    @Test func pairedVenueCorrectionsWithdrawOnlyTheSupersededName() {
        let earlier = "Cinder Wren Cafe"
        let later = "Juniper Sail Coffee"
        for line in [
            "Correction: Juniper Sail Coffee, not Cinder Wren Cafe.",
            "I meant Juniper Sail Coffee, not Cinder Wren Cafe.",
            "Correction: Not Cinder Wren Cafe, but Juniper Sail Coffee.",
            "We visited Juniper Sail Coffee instead of Cinder Wren Cafe."
        ] {
            let rejected = SocialReader.rejections("", [.init(kind: .speech, position: 12, text: line)])
            #expect(rejected.excludes(earlier))
            #expect(!rejected.excludes(later) && !rejected.excludesDrink(earlier) && !rejected.cafes)
        }
        for line in [
            "Correction: Cinder Wren Coffee, not Cinder Wren Cafe.",
            "They wrote:\nCorrection: Juniper Sail Coffee, not Cinder Wren Cafe.",
            "Correction: Juniper Sail Coffee, not Cinder Wren Cafe?",
            "Correction: Juniper Sail Coffee, not Cinder Wren Cafe. Just kidding!",
            "Correction: Image By Juniper Sail Coffee, not Cinder Wren Cafe.",
            "Correction: Juniper Sail Coffee, not North Cinder Wren Cafe."
        ] {
            #expect(!SocialReader.rejections(line, []).excludes(earlier))
        }
    }

    @MainActor
    @Test func contradictoryNumberedCardsKeepTheCafeWithoutSuggestingABranch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Cinder Wren Cafe"
        let caption = name + "\n43 Fable Road, Larkhaven"
        let posts = [(try tiktok(["desc": caption]), source), (try instagram(["caption": ["text": caption]]), reel)]
        let listings = ["43 Fable Road", "65 Sprig Street"].map { street in
            SocialMapPlace(id: street, name: name, address: street + ", Larkhaven", latitude: 7, longitude: 3,
                           coffeeCategory: true, locality: "Larkhaven", district: nil)
        }
        let cases = [(name + "\n65 Sprig Street, Larkhaven", true),
                     (name + "\n43 Fable Rd., Larkhaven", false),
                     ("Willow Rill Cafe\n65 Sprig Street, Larkhaven", false)]
        for (post, url) in posts {
            let link = try #require(SocialPostLink(url))
            for (line, disputed) in cases {
                let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in listings }, inspect: { _ in
                    .init(evidence: [.init(kind: .frame, position: 14, text: line)], framesDecoded: 3)
                })
                let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let initial = SocialTicket(owner: "guest", source: url, findings: first.findings)
                var merged = initial
                let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                merged.checkVideo(checked, against: initial)
                var deferred = initial
                deferred.media = .preview
                deferred.confirm(.whenReady)
                deferred.finishPost(checked.findings, rejected: checked.rejected)
                if disputed {
                    var manual = initial
                    let index = try #require(manual.findings.cafes.firstIndex { $0.name == name })
                    manual.findings.cafes[index].choose(listings[0])
                    manual.checkVideo(checked, against: initial)
                    #expect(manual.findings.cafes.first?.confirmedManually == true)
                    #expect(manual.findings.cafes.first?.chosen?.id == listings[0].id)
                    #expect(deferred.readyIDs(automatic: true).isEmpty)
                }
                for items in [checked.findings, merged.findings, deferred.findings] {
                    let retained = try #require(items.cafes.first { $0.name == name })
                    #expect(retained.chosen == nil)
                    if disputed {
                        #expect(retained.requiresLocationConfirmation == true && retained.directoryChecked == true)
                        #expect(retained.choices.isEmpty && retained.tag == nil && !retained.awaitsLookup)
                    } else {
                        #expect(retained.tag?.street == "43 Fable Road")
                    }
                }
                #expect(checked.rejected.conflictingLocation == disputed)
            }
        }
    }

    private func subtitleBox(_ type: String, _ content: Data) -> Data {
        let size = content.count + 8
        return Data([0, 0, UInt8(size >> 8), UInt8(size & 255)]) + Data(type.utf8) + content
    }

    @Test func webSubtitleBoxesOnlyExposeTimedWords() throws {
        let label = "I visited Copper Lake Cafe in Spring Hill."
        let name = subtitleBox("iden", Data(label.utf8))
        let style = subtitleBox("sttg", Data("align:center".utf8))
        let comment = subtitleBox("vtta", Data("90 ml milk".utf8))
        let body = subtitleBox("payl", Data("<v Friend><b>Honey Tea</b>\n2 tsp honey\n60 ml tea</v>".utf8))
        let cue = subtitleBox("vttc", name + style + body)
        let other = subtitleBox("vttc", subtitleBox("payl", Data("Check <00:00:03.000>the steps.".utf8)))
        let lines = try SocialMovieReader.webSubtitle(comment + cue, start: 2000, end: 4000)
        #expect(lines == ["Honey Tea\n2 tsp honey\n60 ml tea"])
        #expect(try SocialMovieReader.webSubtitle(subtitleBox("vtte", Data()), start: 0, end: 750).isEmpty)
        let voices = try SocialMovieReader.webSubtitle(cue + other, start: 2000, end: 4000)
        #expect(voices.count == 2 && voices.last?.recipeTrim.hasPrefix("Check ") == true)
        #expect(throws: RecipeImportError.self) { try SocialMovieReader.webSubtitle(other, start: 0, end: 2000) }
    }

    @Test func mislabeledOrBrokenWebSubtitlesCannotSupplyAPreparation() {
        let payload = subtitleBox("payl", Data("100 ml milk".utf8))
        let cue = subtitleBox("vttc", payload)
        let bad: [Data] = [
            Data(), Data([0, 0, 0, 0, 118, 116, 116, 99]), Data(repeating: 255, count: 8), Data(cue.dropLast()),
            payload, subtitleBox("vttc", payload + payload), subtitleBox("vtte", payload),
            subtitleBox("vttc", subtitleBox("iden", Data("1 tsp sugar".utf8))),
            subtitleBox("vttc", subtitleBox("payl", Data([0xff, 0xff]))),
            subtitleBox("vttc", subtitleBox("payl", Data(repeating: 65, count: 641))),
            Data(Array(repeating: Array(cue), count: 17).joined()), Data(repeating: 65, count: 8193)
        ]
        for data in bad {
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.webSubtitle(data, start: 0, end: 300) }
        }
        for text in ["https://example.invalid/", "<script>1 tsp sugar</script>", "a\u{2068}b", "1\u{0}2", "1<00:00:00.200>3 ml"] {
            let packet = subtitleBox("vttc", subtitleBox("payl", Data(text.utf8)))
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.webSubtitle(packet, start: 0, end: 300) }
        }
    }

    @MainActor
    @Test func spokenMeasuresStayDistinctFromTimedActions() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let cases = [
            (try tiktok(["desc": "Garden Tea"]), source,
             "One cup of green tea, 2 tablespoons of honey, mix for six minutes",
             ["green tea", "honey"], ["1 cup", "2 tablespoons"], ["mix for six minutes"]),
            (try instagram(["caption": ["text": "Sky Chai"]]), reel,
             "Combine three ounces of black tea in one cup of almond milk, whisk for 4 seconds, let it cool.",
             ["black tea", "almond milk"], ["3 ounces", "1 cup"],
             ["Combine three ounces of black tea in one cup of almond milk", "whisk for 4 seconds", "let it cool."]),
            (try tiktok(["desc": "Plum Syrup"]), source,
             "Add two tablespoons of brown sugar and one cup of plum juice simmer for four minutes let it cool",
             ["brown sugar", "plum juice"], ["2 tablespoons", "1 cup"],
             ["Add two tablespoons of brown sugar and one cup of plum juice", "simmer for four minutes", "let it cool"])
        ]
        for (clip, url, text, names, doses, steps) in cases {
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 3, text: text)], framesDecoded: 3)
            })
            let link = try #require(SocialPostLink(url))
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let recipe = try #require(result.findings.recipes.first)
            #expect(result.findings.recipes.count == 1)
            #expect(recipe.drink.items.map(\.name) == names)
            #expect(recipe.drink.items.map(\.quantity) == doses)
            #expect(recipe.drink.steps == steps)
            var ticket = SocialTicket(owner: "guest", source: url, findings: result.findings)
            ticket.confirm(.whenReady)
            ticket.minimize()
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor
    @Test func aMeasuredSubtitleHeadingWaitsForTheFilmTitle() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 280, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "", "video": ["duration": 24, "playAddr": movie, "subtitleInfos": [track]]])
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
            [.init(kind: .speech, position: 2, text: "One cup of green tea, 2 tablespoons of honey. mix for six minutes")]
        }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 1, text: "Garden Tea")], framesDecoded: 3, speechUnavailable: true)
        })
        let link = try #require(SocialPostLink(source))
        let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let recipe = try #require(read.findings.recipes.first)
        #expect(read.findings.recipes.count == 1)
        #expect(recipe.drink.name == "Garden Tea")
        #expect(recipe.drink.items.map(\.name) == ["green tea", "honey"])
        #expect(recipe.drink.items.map(\.quantity) == ["1 cup", "2 tablespoons"])
    }

    @Test func measuredSpeechKeepsTheDoseWhenTheTitleNamesTwoIngredients() throws {
        let readings = [
            (source, "Black Tea and Honey", "Six ounces of black tea, 2 teaspoons of honey.", "Stir and serve.",
             ["black tea", "honey"], ["6 ounces", "2 teaspoons"]),
            (reel, "Milk and Cream", "Half a cup of milk, 2 ounces of cream.", "Stir well.",
             ["milk", "cream"], ["0.5 cup", "2 ounces"])
        ]
        for (url, name, list, method, ingredients, amounts) in readings {
            let tracks: [[SocialEvidence]] = [
                [.init(kind: .speech, position: 0, text: list), .init(kind: .speech, position: 3, text: " " + method)],
                [.init(kind: .speech, position: 1, text: list + " " + method)]
            ]
            for track in tracks {
                let findings = SocialReader.read(source: url, caption: name, supplemental: track)
                let recipe = try #require(findings.recipes.first)
                #expect(findings.recipes.count == 1)
                #expect(recipe.drink.name == name)
                #expect(recipe.drink.items.map(\.name) == ingredients)
                #expect(recipe.drink.items.map(\.quantity) == amounts)
                #expect(recipe.drink.steps == [method])
                var ticket = SocialTicket(owner: "guest", source: url, findings: findings)
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func spokenRepairRequiresTheSameNamedDosesAndPreservesRowIdentity() throws {
        let first = RecipePortion(name: "Two cups of oat milk")
        let second = RecipePortion(name: "cream", amount: 3, unit: "teaspoons")
        let method = "Whisk until frothy."
        let drink = RecipePart(name: "Oat Milk and Cream", items: [first, second], steps: [method])
        let prior = RecipeImport(source: source, drink: drink, warnings: [SocialRecipeDrafts.mediaWarning])
        func read(_ sentence: String) throws -> RecipeImport {
            var result = SocialFindings(recipes: [prior])
            SocialRecipeDrafts.reconcile(&result, source: source, caption: drink.name, evidence: [
                .init(kind: .speech, position: 0, text: sentence),
                .init(kind: .speech, position: 4, text: method)
            ])
            return try #require(result.recipes.first)
        }
        let recovered = try read("Two cups of oat milk, 3 teaspoons of cream.")
        #expect(recovered.id == prior.id)
        #expect(recovered.drink.items.map(\.id) == [first.id, second.id])
        #expect(recovered.drink.items.first?.quantity == "2 cups")
        #expect(recovered.drink.items.first?.name == "oat milk")
        #expect(recovered.drink.items.last == second)
        #expect(recovered.drink.steps == drink.steps)
        for line in [
            "Two cups of oat milk or cream, 3 teaspoons of cream.",
            "Two cups of oat milk, 3 teaspoons of milk.",
            "Two cups of oat milk, 3 teaspoons of cream if doubling.",
            "Two cups of oat milk, 4 teaspoons of cream.",
            "Two cups of oat milk, 3 teaspoons of cream. Correction: use three cups of oat milk."
        ] {
            let held = try read(line)
            #expect(held.drink.items == drink.items)
            #expect(held.drink.steps == drink.steps)
        }
    }

    @Test func aWithdrawalOnlyRemovesTheIdentifiedMeasuredRecipe() {
        let first = "Recipe: Grove Latte\n1 cup coffee\n2 tablespoons oat milk\nStir and serve."
        let last = "Recipe: Cedar Tea\n160 ml green tea\n8 g honey\nMix until smooth."
        let menu = first + "\n\n" + last
        for message in ["I am retracting my Grove Latte recipe.", "Disregard the first recipe.",
                        "Do not use recipe number one."] {
            let note = SocialEvidence(kind: .speech, position: 32, text: message)
            let notice = SocialReader.rejections(menu, [note])
            #expect(!notice.recipes && notice.excludesDrink("Grove Latte"))
            #expect(!notice.excludesDrink("Cedar Tea"))
            let result = SocialReader.read(source: source, caption: menu, supplemental: [note])
            #expect(result.recipes.map(\.drink.name) == ["Cedar Tea"])
        }
        let note = SocialEvidence(kind: .frame, position: 15, text: "The second recipe has been withdrawn.")
        let result = SocialReader.read(source: reel, caption: menu, supplemental: [note])
        #expect(result.recipes.map(\.drink.name) == ["Grove Latte"])
        for note in ["Do not make this recipe.", "Do not use the first recipe without a grinder.",
                     "I made a mistake in the lighting.", "I did not withdraw the second recipe."] {
            let notice = SocialReader.rejections(menu, [.init(kind: .speech, position: 6, text: note)])
            #expect(!notice.excludesDrink("Grove Latte") && !notice.excludesDrink("Cedar Tea"))
        }
    }

    @Test func unsafeRecipeCannotSurviveAWrappedHeading() {
        let card = SocialEvidence(kind: .frame, position: 4,
                                  text: "Forest\nMocha\n60 ml espresso\n2 tsp syrup\n140 ml milk\nStir well.")
        for notice in ["Do not make this recipe. It is unsafe.", "This recipe is unsafe.",
                       "Do not use the recipe as posted."] {
            let result = SocialReader.read(source: reel, caption: notice, supplemental: [card])
            #expect(result.recipes.isEmpty)
        }
        let qualified = SocialReader.read(source: reel, caption: "Do not make this recipe if you dislike milk.",
                                          supplemental: [card])
        #expect(qualified.recipes.count == 1)
    }

    @Test func aDisputedAmountRetainsTheEvidenceButRequiresReview() throws {
        let recipe = "Pear Chai\n1 cup tea\n2 tablespoons oat milk\nStir well."
        for line in ["I got the proportions wrong.", "The measurements in the caption are inaccurate.",
                     "Please disregard these quantities.", "For oat milk, use 3 tbsp."] {
            let note = SocialEvidence(kind: .speech, position: 15, text: line)
            let result = SocialReader.read(source: source, caption: recipe, supplemental: [note])
            let row = try #require(result.recipes.first)
            #expect(row.drink.items.map(\.quantity) == ["1 cup", "2 tablespoons"])
            #expect(row.drink.steps == ["Stir well."])
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
            ticket.confirm(.whenReady)
            ticket.minimize()
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
        for track in [["For milk, use 3 tbsp."], ["For oat milk, use 3 tbsp.", "Only if you want it sweeter."],
                      ["For oat milk, use 2 tbsp."], ["The quantities in my previous post were wrong."]] {
            let notes = track.enumerated().map { SocialEvidence(kind: .speech, position: $0.offset, text: $0.element) }
            let result = SocialReader.read(source: source, caption: recipe, supplemental: notes)
            let row = try #require(result.recipes.first)
            #expect(!row.warnings.contains { $0.contains("3 tbsp") || $0.contains("mentions a correction") })
        }
    }

    @Test func timedSpeechPreservesCorrectionsAndUncertainObjects() throws {
        let title = "Rose Foam"
        let action = "Add one cup of cream and three tablespoons of milk whisk for three minutes let it cool"
        let cue = SocialEvidence(kind: .speech, position: 7, text: action)
        let split = try #require(SocialRecipeDrafts.separatedSpokenList(title, [cue]))
        #expect(split.count == 1)
        #expect(split.first?.position == cue.position)
        #expect(split.first?.text.split(whereSeparator: \.isNewline).count == 3)
        let correction = SocialEvidence(kind: .frame, position: 8, text: "Correction: use two cups of cream.")
        #expect(SocialRecipeDrafts.separatedSpokenList(title, [cue, correction]) == nil)
        for tail in [" if doubling", " unless cold", " but use a different dose", " or skip it"] {
            let other = SocialEvidence(kind: .speech, position: 3, text: action + tail)
            #expect(SocialRecipeDrafts.separatedSpokenList(title, [other]) == nil)
        }
    }

    @MainActor
    @Test func aSpokenVisitCanRetainAProperNameWithoutGuessingAnAddress() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let posts = [(try tiktok(["desc": ""]), source), (try instagram(["caption": ["text": ""]]), reel)]
        let visits = [
            ("Today we are at the Dune Point coffee in St. Vega.", "Dune Point Coffee", "St. Vega"),
            ("We stopped at Pepper Leaf caf\u{00E9} in Clear Bay.", "Pepper Leaf Cafe", "Clear Bay"),
            ("I visited a cafe called Orchid Barrel coffee in Mt. Elm.", "Orchid Barrel Coffee", "Mt. Elm"),
            ("First stop: The Cloud Dune coffee in Oak Harbor.", "The Cloud Dune Coffee", "Oak Harbor")
        ]
        for (post, url) in posts {
            let link = try #require(SocialPostLink(url))
            for (line, name, city) in visits {
                let audio = SocialEvidence(kind: .speech, position: 1, text: line, channel: .dictation)
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [audio], framesDecoded: 3)
                })
                let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let shop = try #require(checked.findings.cafes.first)
                #expect(checked.stage == .partial && checked.findings.incomplete)
                #expect(checked.findings.cafes.count == 1 && shop.name == name && shop.city == city)
                #expect(shop.requiresLocationConfirmation == true && shop.chosen == nil && shop.choices.isEmpty)
                var ticket = SocialTicket(owner: "guest", source: url, findings: checked.findings)
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
            let title = "Today we are at the Anchor Pearl coffee in West Ash."
            let excluded: [(String, Set<String>)] = [
                (title, ["anchor pearl coffee"]), (title, ["the anchor pearl coffee"]),
                ("We walked to the Hill Phoenix cafe in Glen St.", []),
                ("We walked to the Hill Phoenix cafe in 34 Elm Dr.", []),
                ("Today we are at the ocean breeze cafe in Somerton.", []),
                ("We never visited Hill Phoenix coffee in West Milan.", []),
                ("We walked to the Hill Phoenix cafe in Glen City. Do not share this location.", [])
            ]
            for (line, names) in excluded {
                let audio = SocialEvidence(kind: .speech, position: 1, text: line, channel: .dictation)
                let reader = SocialDeviceReader(load: { _ in post }, senderRejections: .init(objects: names),
                                                inspect: { _ in .init(evidence: [audio], framesDecoded: 3) })
                let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(checked.findings.cafes.isEmpty)
            }
        }
    }

    @MainActor
    @Test func aBackupVoiceCannotSupplyANewDrinkOnABrokenFilm() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let text = "Orange Latte\n35 ml espresso\n120 ml milk\n15 ml orange syrup\nStir well."
        let voice = SocialEvidence(kind: .speech, position: 5, text: text, channel: .dictation)
        let stop = SocialEvidence(kind: .speech, position: 6, text: "For external use only. Do not drink it.", channel: .dictation)
        for (make, url) in [(try tiktok(["desc": "Our morning"]), source),
                            (try instagram(["caption": ["text": "Our morning"]]), reel)] {
            let link = try #require(SocialPostLink(url))
            for decoded in [0, 2] {
                let reader = SocialDeviceReader(load: { _ in make }, inspect: { _ in
                    .init(evidence: [voice], incomplete: true, framesDecoded: decoded)
                })
                do {
                    let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                    #expect(read.findings.recipes.isEmpty && read.findings.incomplete)
                } catch RecipeImportError.unreadable {
                    #expect(decoded == 0)
                }
            }
        }
        for (post, url) in [(try tiktok(["desc": text]), source), (try instagram(["caption": ["text": text]]), reel)] {
            let link = try #require(SocialPostLink(url))
            for decoded in [0, 2] {
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [stop], incomplete: true, framesDecoded: decoded)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.findings.recipes.isEmpty && read.rejected.recipes)
            }
        }
    }

    @Test func aBackupTranscriptIsLocalToPublicReadsAndKeepsItsSource() {
        var words = SocialMovieReader.Transcript()
        words.reviewOnly = true
        words.receive("Earlier draft", final: false, start: 1, limit: 20)
        words.receive("Our second stop", final: true, start: 4, limit: 20)
        var post = SocialMovieReader.Result()
        var supplied = post
        post.incorporate(words, publicPost: true)
        supplied.incorporate(words, publicPost: false)
        #expect(supplied.incomplete && supplied.evidence.isEmpty)
        let cues = SocialPostEvidence(caption: "", media: post.evidence, cues: [])
        #expect(cues.audio.count == 1 && cues.audio.first?.channel == .dictation)
        #expect(cues.blocks.map(\.text) == ["Our second stop"] && cues.blocks.first?.position == 4)
        #expect(cues.blocks.first?.channel == .spoken && cues.subtitles.isEmpty)
    }

    @MainActor
    @Test func aBackupTranscriptCanDisputeButCannotConfirmOrReplaceARecipe() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let title = "Spiced Latte"
        let list = title + "\n30 ml espresso\n140 ml milk\n2 tsp honey\nStir well."
        for (post, url) in [(try tiktok(["desc": list]), source), (try instagram(["caption": ["text": list]]), reel)] {
            let link = try #require(SocialPostLink(url))
            for cue in ["Welcome back.", "Change the honey to 3 tsp.", "For external use only. Do not drink it."] {
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [.init(kind: .speech, position: 3, text: cue, channel: .dictation)], framesDecoded: 8)
                })
                let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(result.stage == .partial && result.findings.incomplete)
                #expect(result.findings.captionRecipe == nil && result.findings.draftSource == nil)
                let initial = SocialTicket(owner: "guest", source: url, findings: first.findings)
                var visible = initial
                visible.checkVideo(result, against: initial)
                #expect(visible.selectedIDs.isEmpty && visible.captionForConfirmation == nil)
                var ticket = initial
                ticket.saveWhenReady(continuing: initial)
                ticket.finishPost(result.findings, rejected: result.rejected)
                #expect(ticket.selectedIDs.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
                if cue.hasPrefix("For") {
                    #expect(result.findings.recipes.isEmpty && ticket.findings.recipes.isEmpty)
                } else {
                    let recipe = try #require(result.findings.recipes.first)
                    #expect(recipe.drink.name == title && recipe.drink.items.map(\.quantity) == ["30 ml", "140 ml", "2 tsp"])
                    if cue.hasPrefix("Change") { #expect(!recipe.warnings.isEmpty) }
                }
            }
        }
    }

    @MainActor
    @Test func aCompleteBackupListCanBeReviewedButPartialNarrationCannotFillInAnIngredient() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        for (post, url) in [(try tiktok(["desc": "Peach Tea"]), source), (try instagram(["caption": ["text": "Peach Tea"]]), reel)] {
            let link = try #require(SocialPostLink(url))
            for (cue, keep) in [("160 ml black tea 30 ml peach juice then stir well", true),
                                ("My morning walk by the river", false),
                                ("160 ml black tea 30 ml peach juice", false)] {
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [.init(kind: .speech, position: 4, text: cue, channel: .dictation)], framesDecoded: 8)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.stage == .partial && read.findings.incomplete)
                #expect(read.findings.recipes.count == (keep ? 1 : 0))
                if keep {
                    let recipe = try #require(read.findings.recipes.first)
                    #expect(recipe.drink.items.map(\.name) == ["black tea", "peach juice"])
                    #expect(recipe.drink.steps == ["then stir well"])
                    var ticket = SocialTicket(owner: "guest", source: url, findings: read.findings)
                    #expect(ticket.captionForConfirmation == nil && ticket.draftForConfirmation == nil)
                    ticket.confirm(.whenReady)
                    ticket.minimize()
                    #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
                }
            }
        }
    }

    @Test func aSpokenSplitCannotDiscardConditionsOrOtherEvidence() {
        let title = "Meadow Tea"
        let list = "60 ml green tea 120 ml lemon juice 2 g honey"
        for ending in [" if doubling shake well", " then shake hands", " mix powder", " shake well unless making one",
                       " and some sugar shake well", " with a little syrup stir well", " then add 5 ml water"] {
            let cue = SocialEvidence(kind: .speech, position: 2, text: list + ending)
            #expect(SocialRecipeDrafts.separatedSpokenList(title, [cue]) == nil)
        }
        let cue = SocialEvidence(kind: .speech, position: 2, text: list + " shake until frothy")
        let note = SocialEvidence(kind: .frame, position: 5, text: "Correction: 3 grams of honey.")
        #expect(SocialRecipeDrafts.separatedSpokenList(title, [cue, note]) == nil)
        #expect(SocialRecipeDrafts.separatedSpokenList(title + "\n1 tsp syrup", [cue]) == nil)
    }


    @Test func aDamagedTrackCanOnlySupplyReasonsToWithholdASuggestion() {
        let protected = SocialEvidence(kind: .speech, position: 3, text: "Where I live.", channel: .noticeOnly)
        let street = SocialEvidence(kind: .frame, position: 2, text: "51 Library Lane")
        let recipe = SocialEvidence(kind: .speech, position: 7, text: "130 ml juice\n20 ml lime syrup", channel: .noticeOnly)
        let notes = SocialPostEvidence(caption: "", media: [protected, street, recipe], cues: [])
        #expect(notes.audio.isEmpty && notes.subtitles.isEmpty && notes.truncated)
        #expect(notes.notices.cafes)
        #expect(notes.blocks.map(\.text) == [street.text])
        let veto = SocialEvidence(kind: .speech, position: 1, text: "We never visited Marble Lookout.", channel: .timed)
        let selected = SocialEvidence(kind: .speech, position: 1, text: "A quick coffee.")
        let alternate = SocialPostEvidence(caption: "", media: [veto], cues: [selected], taggedBusiness: "Marble Lookout")
        #expect(alternate.notices.excludes("Marble Lookout") && !alternate.notices.excludes("Another place"))
        #expect(!alternate.blocks.contains { $0.text.contains("Marble") })
    }

    @MainActor
    @Test func aSingleSpokenListCanEndWithItsOwnPreparation() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let title = "Grove Latte"
        let clips = [
            (try tiktok(["desc": title]), source, "60ml espresso 120ml milk 2tsp pear syrup stir well", "stir well"),
            (try instagram(["caption": ["text": title]]), reel,
             "60 ml espresso 120 ml milk 2 tsp pear syrup then whisk until smooth", "then whisk until smooth")
        ]
        for (clip, url, text, step) in clips {
            let link = try #require(SocialPostLink(url))
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 2, text: text)], framesDecoded: 3)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let recipe = try #require(result.findings.recipes.first)
            #expect(recipe.drink.items.map(\.name) == ["espresso", "milk", "pear syrup"])
            #expect(recipe.drink.items.map(\.quantity) == ["60 ml", "120 ml", "2 tsp"])
            #expect(recipe.drink.steps == [step])
            var ticket = SocialTicket(owner: "guest", source: url, findings: result.findings)
            ticket.confirm(.whenReady)
            ticket.minimize()
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor
    @Test func repeatedSubtitleDoesNotBindTheVerbToTheLastIngredient() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 286, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "Grove Latte", "video": ["duration": 24, "playAddr": movie, "subtitleInfos": [track]]])
        let link = try #require(SocialPostLink(source))
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
            [.init(kind: .speech, position: 2, text: "60 ml espresso 120 ml milk 2 tsp pear syrup stir well"),
             .init(kind: .speech, position: 9, text: "stir well")]
        }, inspect: { _ in .init(evidence: [], framesDecoded: 3, speechUnavailable: true) })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let recipe = try #require(first.findings.recipes.first)
        #expect(recipe.drink.items.last?.name == "pear syrup")
        #expect(recipe.drink.steps == ["stir well"])
    }

    @Test func aResidenceNoticeCanReferToAnAddressInAnotherSource() {
        let residence = SocialEvidence(kind: .speech, position: 1, text: "This is my house.", channel: .timed)
        let voice = SocialEvidence(kind: .speech, position: 5, text: "The market opens at dawn.")
        let label = "72 Garden Road"
        let selected = SocialEvidence(kind: .speech, position: 1, text: "Our morning.")
        for field in ["cover", "frame", "voice", "sidecar", "description"] {
            let title = SocialEvidence(kind: field == "frame" ? .frame : .speech, position: 5, text: label)
            var media = [residence, voice]
            if field == "frame" || field == "voice" { media.append(title) }
            let evidence = SocialPostEvidence(caption: "A morning stop", media: media,
                                              cues: field == "sidecar" ? [selected, title] : [selected],
                                              cover: field == "cover" ? label : nil,
                                              description: field == "description" ? label : nil)
            #expect(evidence.truncated && evidence.notices.cafes, "\(field)")
            #expect(!evidence.notices.possibleAddressReference)
            #expect(!evidence.blocks.contains { $0.text.contains("house") })
        }
        let publicNote = SocialPostEvidence(caption: "Sunday coffee", media: [residence], cues: [selected])
        #expect(!publicNote.notices.cafes)
    }

    @MainActor
    @Test func aCompetingSubtitleCanProtectAnAddressOnThePhotoOrSharedText() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let coverLine = "📍 Star Arch Coffee\n72 Garden Road, Moss Vale"
        for (seed, url) in [(try tiktok(["desc": ""]), source), (try instagram(["caption": ["text": ""]]), reel)] {
            let link = try #require(SocialPostLink(url))
            var input = seed
            input.subtitles = input.movie
            let post = input
            for sender in [true, false] {
                let host: SocialHostEvidence? = sender ? .init(caption: coverLine, evidence: [], incomplete: false) : nil
                let page = SocialDeviceReader(load: { _ in post }, host: host, subtitles: { _ in
                    [.init(kind: .speech, position: 0, text: "A morning stop.")]
                }, inspect: { _ in
                    var items = [SocialEvidence(kind: .speech, position: 1, text: "This is my house.", channel: .timed)]
                    if !sender { items.append(.init(kind: .frame, position: 1, text: coverLine)) }
                    return .init(evidence: items, framesDecoded: 5)
                })
                let read = try await page.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.rejected.cafes && read.findings.cafes.isEmpty && read.findings.incomplete)
            }
        }
    }

    @Test func localMovieCuesRecognizeOnlyTheDeclaredBytes() throws {
        func packet(_ bytes: Data) -> Data {
            Data([UInt8(bytes.count >> 8), UInt8(bytes.count & 255)]) + bytes
        }
        let wrapped = "Tea\n60 ml water\n1 tsp honey"
        let visible = Data(wrapped.utf8)
        let styled = packet(visible) + Data([0, 0, 0, 10, 115, 116, 121, 108, 0, 0])
        #expect(try SocialMovieReader.subtitleText(styled) == wrapped)
        #expect(try SocialMovieReader.subtitleText(packet(Data([239, 187, 191]) + visible)) == wrapped)
        for (encoding, prefix) in [(String.Encoding.utf16LittleEndian, Data([255, 254])), (.utf16BigEndian, Data([254, 255]))] {
            let cue = "📍 Tea House"
            let body = try #require(cue.data(using: encoding))
            #expect(try SocialMovieReader.subtitleText(packet(prefix + body)) == cue)
        }
        #expect(try SocialMovieReader.subtitleText(Data([0, 0])) == "")
        #expect(try SocialMovieReader.subtitleText(packet(Data(repeating: 97, count: 640))).utf8.count == 640)
    }

    @Test func aBadMovieCueCannotBeReadAsAnotherIngredientOrAddress() {
        let invalid = [Data(), Data([1]), Data([0, 3, 97]), Data([0, 1, 0xC2]),
                       Data([0, 3, 0xFE, 0xFF, 65]), Data(repeating: 0, count: 8193)]
        for bad in invalid {
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.subtitleText(bad) }
        }
        for text in ["water\0salt", "1 tsp\u{202e} honey", "<b>coffee</b>", "https://example.invalid/",
                     String(repeating: "a", count: 641)] {
            let size = text.utf8.count
            let packet = Data([UInt8(size >> 8), UInt8(size & 255)]) + Data(text.utf8)
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.subtitleText(packet) }
        }
    }


    @MainActor
    @Test func aNamedRetractionInTheMovieOutranksTheEarlierTag() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let caption = "An afternoon coffee."
        let posts = [
            (try tiktok(["desc": caption, "poi": taggedShop]), source),
            (try instagram(["caption": ["text": caption], "location": reelTag]), reel)
        ]
        for (post, url) in posts {
            let tag = try #require(post.taggedCafe)
            let link = try #require(SocialPostLink(url))
            let notice = SocialEvidence(kind: .speech, position: 8,
                                        text: "We never actually visited \(tag.name).")
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                .init(evidence: [notice], framesDecoded: 4)
            })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            try #require(first.stage == .caption && first.findings.cafes.first?.name == tag.name)
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.rejected.excludes(tag.name) && !checked.rejected.cafes)
            #expect(checked.findings.cafes.isEmpty)
            let initial = SocialTicket(owner: "guest", source: url, findings: first.findings)
            var live = initial
            live.checkVideo(checked, against: initial)
            #expect(live.findings.cafes.isEmpty)
            var saved = initial
            saved.saveWhenReady(continuing: initial)
            saved.minimize()
            saved.finishPost(checked.findings, rejected: checked.rejected)
            #expect(saved.valid && saved.findings.cafes.isEmpty && saved.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor
    @Test func anIsolatedMediaVisitRemainsUnresolvedWithoutAListing() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let seeds = [(try tiktok(["desc": ""]), source), (try instagram(["caption": ["text": ""]]), reel)]
        for (seed, url) in seeds {
            let link = try #require(SocialPostLink(url))
            let line = "I visited Paddle Stone Coffee in North Creek."
            let speech = SocialEvidence(kind: .speech, position: 3, text: line)
            let frame = SocialEvidence(kind: .frame, position: 3, text: line)
            let cases: [([SocialEvidence], [SocialEvidence])] = [([speech], []), ([], [speech]), ([], [frame])]
            for (cues, media) in cases {
                var item = seed
                item.subtitles = cues.isEmpty ? nil : item.movie
                let post = item
                let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in cues }, inspect: { _ in
                    .init(evidence: media, framesDecoded: 4)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let shop = try #require(read.findings.cafes.first)
                #expect(read.findings.cafes.count == 1 && shop.name == "Paddle Stone Coffee" && shop.city == "North Creek")
                #expect(shop.requiresLocationConfirmation == true && shop.choices.isEmpty && shop.chosen == nil)
                var ticket = SocialTicket(owner: "guest", source: url, findings: read.findings)
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
            let question = SocialEvidence(kind: .speech, position: 1, text: "I visited Paddle Stone Coffee in North Creek?")
            let caution = SocialEvidence(kind: .frame, position: 6, text: "A private popup for our family at home.")
            for media in [[question], [speech, caution]] {
                let reader = SocialDeviceReader(load: { _ in seed }, inspect: { _ in
                    .init(evidence: media, framesDecoded: 4)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.findings.cafes.isEmpty)
            }
        }
    }

    @Test func embeddedCuesHaveTheirOwnTimelineAndCannotCompleteAnUnrelatedUtterance() {
        let voice = SocialEvidence(kind: .speech, position: 1, text: "For the next cup, use three")
        let pressed = SocialEvidence(kind: .speech, position: 2, text: "teaspoons of cocoa", channel: .timed)
        let notes = SocialPostEvidence(caption: "", media: [voice, pressed], cues: [])
        #expect(notes.audio.map(\.text) == [voice.text])
        #expect(notes.subtitles.map(\.text) == [pressed.text])
        #expect(notes.blocks.count == 2 && !notes.truncated)
        #expect(!notes.blocks.contains { $0.text.contains("three teaspoons") })
        #expect(notes.blocks.contains { $0.channel == .timed && $0.position == 2 })
        let sidecar = SocialEvidence(kind: .speech, position: 2, text: pressed.text)
        let equal = SocialPostEvidence(caption: "", media: [pressed], cues: [sidecar])
        #expect(!equal.truncated && equal.audio.isEmpty)
        #expect(equal.blocks.count == 1 && equal.blocks.first?.channel == .timed)
    }

    @Test func conflictingSubtitleTracksCanVetoABusinessButCannotCreateANewStop() {
        let other = [
            SocialEvidence(kind: .speech, position: 0, text: "Please do not share this address.", channel: .timed),
            SocialEvidence(kind: .speech, position: 8, text: "A stop at Clover Bell Coffee.", channel: .timed)
        ]
        let main = SocialEvidence(kind: .speech, position: 2, text: "Our weekend.")
        let observations = SocialPostEvidence(caption: "Third stop", media: other, cues: [main])
        #expect(observations.truncated && observations.notices.cafes)
        #expect(observations.audio.isEmpty)
        #expect(observations.blocks.map(\.text) == [main.text])
    }

    @MainActor
    @Test func aMissingAdvertisedTranscriptStillMattersWithTextInsideTheMovie() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let line = "Recipe: Winter Tea\n130 ml tea\n2 tsp orange syrup\nStir and serve."
        let text = SocialEvidence(kind: .speech, position: 2, text: line, channel: .timed)
        for (seed, url) in [(try tiktok(["desc": ""]), source), (try instagram(["caption": ["text": ""]]), reel)] {
            let link = try #require(SocialPostLink(url))
            for missing in [false, true] {
                var candidate = seed
                if missing { candidate.subtitles = candidate.movie }
                let post = candidate
                let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in [] }, inspect: { _ in
                    .init(evidence: [text], framesDecoded: 9, speechUnavailable: true)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let recipe = try #require(read.findings.recipes.first)
                #expect(recipe.drink.items.map(\.quantity) == ["130 ml", "2 tsp"])
                #expect(recipe.drink.steps == ["Stir and serve."])
                #expect(read.findings.incomplete == missing)
                #expect(read.stage == (missing ? .partial : .video))
                var ticket = SocialTicket(owner: "guest", source: url, findings: read.findings)
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @MainActor
    @Test func aTownOnTheTitleCardCanContradictOnlyTheLocationOfAPreview() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Firefly Pocket Coffee"
        let listing = SocialMapPlace(id: "tag", name: name, address: "53 Apple Road, Stone End, Elm Haven, West Coast",
                                     latitude: 33, longitude: -76, coffeeCategory: true, locality: "Elm Haven", district: "Stone End")
        let input = try tiktok(["desc": "We visited \(name).",
                                "poi": ["name": "Elm Haven", "ttTypeNameTiny": "City"]])
        let link = try #require(SocialPostLink(source))
        for (town, supported) in [("Elm Haven", true), ("Stone End", true), ("West Coast", true), ("Hill Flower", false)] {
            let label = town == "West Coast" || town == "Stone End" ? "I went to \(name) in \(town)." :
                "Our first stop\n\(name)\n\(town), VA"
            let reader = SocialDeviceReader(load: { _ in input }, searchVenue: { _ in [listing] }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 1, text: label)],
                      framesDecoded: 1, speechUnavailable: true)
            })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            let preview = SocialTicket(owner: "guest", source: source, findings: first.findings)
            let original = try #require(preview.findings.cafes.first)
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            var shown = preview
            shown.checkVideo(checked, against: preview)
            let row = try #require(shown.findings.cafes.first)
            #expect(row.id == original.id && row.name == name && row.chosen == nil)
            #expect(row.choices == (supported ? [listing] : []), "\(town)")
            if !supported {
                #expect(row.city.isEmpty && !row.awaitsLookup && row.requiresLocationConfirmation == true)
                var edited = preview
                edited.findings.cafes[0].choose(listing)
                edited.checkVideo(checked, against: preview)
                #expect(edited.findings.cafes.first?.chosen == listing)
                var queued = preview
                queued.media = .preview
                queued.confirm(.whenReady)
                queued.finishPost(checked.findings, rejected: checked.rejected)
                let kept = try #require(queued.findings.cafes.first)
                #expect(kept.name == name && !kept.hasAddressToReview && !kept.awaitsLookup)
                #expect(queued.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @MainActor
    @Test func singleVisitKeepsItsNameWithoutBorrowingAnIncompatibleCity() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let label = "Brown Pine Cafe"
        let here = SocialMapPlace(id: "city", name: label, address: "31 Blue Drive, Swan Dale", latitude: 33,
                                  longitude: -84, coffeeCategory: true, locality: "Swan Dale")
        let link = try #require(SocialPostLink(source))
        for (channel, story) in [(SocialEvidence.Kind.speech, "We visited \(label).\nMarble Ridge, OH"),
                                 (.frame, "Looking for good coffee in Marble Ridge? \(label) is at 31 Blue Drive."),
                                 (.frame, "\(label)\n📍Marble Ridge, IN")] {
            let input = try tiktok(["desc": "", "poi": ["name": "Swan Dale", "ttTypeNameTiny": "City"]])
            let reader = SocialDeviceReader(load: { _ in input }, searchVenue: { _ in [here] }, inspect: { _ in
                .init(evidence: [.init(kind: channel, position: 4, text: story)], framesDecoded: 1, speechUnavailable: false)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let kept = try #require(result.findings.cafes.first)
            #expect(kept.name == label && kept.city.isEmpty && kept.area.isEmpty)
            #expect(!kept.awaitsLookup && !kept.hasAddressToReview && kept.chosen == nil)
        }
    }

    @Test func aSecondShopOrAnUnrelatedTownDoesNotCancelTheVisit() throws {
        let name = "Cedar Monarch Coffee"
        let city = "Glass Ridge"
        let first = SocialCafe(name: name, city: city)
        for story in ["I live in Clear Oak. I went to \(name) in \(city).",
                      "Coffee in Clear Oak before we left for \(city). Now we are at \(name).",
                      "Our coffee tour!\n1. \(name) in \(city)\n2. North Fern Cafe in Clear Oak."] {
            let post = try tiktok(["desc": story, "poi": ["name": city, "ttTypeNameTiny": "City"]])
            let clips = SocialPostEvidence(caption: story, media: [], cues: [])
            let cited = SocialVenueTimeline.disputedCity(post, observations: clips,
                                                        found: .init(cafes: [first]), supporting: [])
            #expect(cited == nil, "\(story)")
        }
    }

    @Test func aNumberedStreetCanCompleteOnePublicVisitInTheSamePassage() throws {
        let local = SocialMapPlace(id: "here", name: "Granite Finch Coffee", address: "52 Violet Road, Bay Heath",
                                   latitude: 41, longitude: -71, coffeeCategory: true, locality: "Bay Heath")
        var other = local
        other.id = "other"
        other.address = "94 Violet Road, Bay Heath"
        let stories = ["Morning coffee in Bay Heath. We went to Granite Finch Coffee on 52 Violet Road for a latte.",
                       "Looking for good coffee in Bay Heath? Granite Finch Coffee is at 52 Violet Road.",
                       "We visited Granite Finch Coffee. You can find them at 52 Violet Road, Bay Heath."]
        for story in stories {
            for kind in [nil, SocialEvidence.Kind.frame, .speech] {
                let item = try tiktok(["desc": kind == nil ? story : ""])
                let blocks = kind.map { [SocialEvidence(kind: $0, position: 3, text: story)] } ?? []
                let (clues, _) = SocialVenueTimeline.statedStores(item, evidence: blocks, found: .init(), tour: false)
                #expect(clues.count == 1, "\(story)")
                guard let clue = clues.first else { continue }
                #expect(clue.clue.directoryQuery == "Granite Finch Coffee, Bay Heath")
                #expect(clue.checked([other]) == nil)
                let place = try #require(clue.checked([other, local]))
                #expect(place.choices == [local] && place.chosen == nil)
                #expect(place.requiresLocationConfirmation == true && place.tag?.street == "52 Violet Road")
            }
        }
    }

    @Test func aTownSuffixWithoutAStreetOnlyFiltersTheSameStore() throws {
        let name = "Alder Vellum Coffee", town = "West Amberleaf"
        let local = SocialMapPlace(id: "local", name: name, address: "91 Meadow St, \(town), XG 78471",
                                   latitude: 5, longitude: 8, coffeeCategory: true, locality: town)
        var other = local
        other.id = "other"
        other.address = "14 Reed St, \(town), XB 90871"
        for caption in ["We stopped at \(name) in \(town), XG.", "We visited \(name) in \(town),XG!",
                        "\(name) in \(town), XG", "📍 \(name), \(town), XG"] {
            let post = try tiktok(["desc": caption])
            let initial = SocialReader.read(source: source, caption: caption)
            let visit = initial.cafes.first ?? SocialCafeTag.locationClue(nil, caption: caption, evidence: [])
            var shop = try #require(visit, "\(caption)")
            #expect(shop.name == name && shop.city == town && shop.area.isEmpty, "\(caption)")
            #expect(shop.tag?.regionCode == "XG" && shop.directoryQuery == "\(name), \(town)", "\(caption)")
            shop.resolve([other, local])
            #expect(shop.choices == [local] && shop.chosen == nil && shop.requiresLocationConfirmation == true)
            shop.resolve([other])
            #expect(shop.choices.isEmpty && shop.taggedMatch == nil)
            let fallback = SocialVenueTimeline.statedStores(post, evidence: [], found: .init(), tour: false).0
            for stop in fallback {
                #expect(stop.clue.directoryQuery == "\(name), \(town)" && stop.checked([other]) == nil)
            }
        }
    }

    @Test func aTownWithARegionCannotMatchJustTheDistrictOfAnotherCity() throws {
        let title = "Pine Window Coffee", town = "Swallow Ridge"
        let caption = "📍 \(title), \(town), XA"
        let result = SocialReader.read(source: source, caption: caption)
        var shop = try #require(result.cafes.first)
        #expect(shop.tag?.regionCode == "XA" && shop.city == town)
        for suffix in ["XA", "XB"] {
            let namesake = SocialMapPlace(id: "other", name: title,
                                          address: "44 Grove Ln, \(town), Rosefield, \(suffix) 97391",
                                          latitude: 5, longitude: 7, coffeeCategory: true,
                                          locality: "Rosefield", district: town)
            shop.resolve([namesake])
            #expect(shop.choices.isEmpty && shop.chosen == nil && shop.taggedMatch == nil)
        }
        let local = SocialMapPlace(id: "here", name: title, address: "3 Ocean St, \(town), XA 80736",
                                   latitude: 1, longitude: 8, coffeeCategory: true, locality: town, district: "Old Port")
        shop.resolve([local])
        #expect(shop.choices == [local] && shop.chosen == nil)
    }

    @Test func aRegionMustFollowTheSameTownAndCannotBePartOfAnotherLabel() throws {
        let name = "Birch Drop Cafe", town = "Thornvale"
        let visit = "We stopped at \(name) in \(town)"
        for ending in [". XG.", ", xg.", ", Xg.", ", XGR.", ", XG Market.", ", Northland, XG.",
                       ", XG.example", ", XG@social.example", ", XG. Correction: \(town), XB.",
                       ". Coffee in Westmere, XG.", ". We visited another cafe in \(town), XG."] {
            let text = visit + ending
            let candidate = SocialCafeTag.locationClue(nil, caption: text, evidence: [])
            #expect(candidate?.tag?.regionCode == nil, "\(text)")
            let post = try tiktok(["desc": text])
            let stops = SocialVenueTimeline.statedStores(post, evidence: [], found: .init(), tour: false).0
            #expect(stops.allSatisfy { $0.clue.tag?.regionCode == nil }, "\(text)")
        }
        let ordinary = SocialReader.read(source: source, caption: "📍 \(name), Garnet Hill, \(town)")
        let shop = try #require(ordinary.cafes.first)
        #expect(shop.city == town && shop.area == "Garnet Hill" && shop.tag?.regionCode == nil)
        let coded = visit + ", XG."
        #expect(SocialCafeTag.locationClue("Other Town", caption: coded, evidence: []) == nil)
        #expect(SocialCafeTag.locationClue(nil, caption: coded + " Please keep the location private.", evidence: []) == nil)
    }

    @Test func aSingleCaptionRegionSurvivesDecorationsAndAnAgreeingCityTag() throws {
        let name = "Birch Drop Cafe", town = "Thornvale"
        for ending in [" today.", " and we tried their latte.", ". Great coffee!", "\n✨\n#coffeestop #travel"] {
            let caption = "We stopped at \(name) in \(town),XG" + ending
            let clue = try #require(SocialCafeTag.locationClue(town, caption: caption, evidence: []), "\(caption)")
            #expect(clue.tag?.regionCode == "XG" && clue.directoryQuery == "\(name), \(town)", "\(caption)")
        }
        let pin = "📍 \(name), \(town),XG"
        let decorated = SocialReader.read(source: source, caption: "#coffee\n" + pin + "\n🌿\n#coffeestop")
        #expect(decorated.cafes.first?.tag?.regionCode == "XG")
        let separate = SocialReader.read(source: source, caption: pin + "\n📍 \(name), \(town), XB")
        #expect(separate.cafes.count == 2)
        #expect(separate.cafes.allSatisfy { $0.chosen == nil })
    }

    @MainActor
    @Test func aCompleteVisitInAnObservationCanNarrowTheListingWithoutNamingANewPlace() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Plum Bell Coffee", town = "West Grove"
        let line = "We stopped at \(name) in \(town), XE."
        let here = SocialMapPlace(id: "local", name: name, address: "9 Red Rd, \(town), XE 82479",
                                  latitude: 3, longitude: 5, coffeeCategory: true, locality: town)
        let away = SocialMapPlace(id: "away", name: name, address: "33 Coast St, \(town), XC 16387",
                                  latitude: 5, longitude: 6, coffeeCategory: true, locality: town)
        let link = try #require(SocialPostLink(source))
        for kind in ["subtitles", "voice", "screen"] {
            var page = try tiktok(["desc": "My new cafe stop!"])
            if kind == "subtitles" { page.subtitles = URL(string: movie) }
            let post = page
            let observation = SocialEvidence(kind: kind == "screen" ? .frame : .speech, position: 3, text: line)
            for matches in [[away, here], [away]] {
                let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in kind == "subtitles" ? [observation] : [] },
                    searchVenue: { _ in matches }, inspect: { _ in
                        .init(evidence: kind == "subtitles" ? [] : [observation], framesDecoded: 1,
                              speechUnavailable: kind != "voice")
                    })
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let places = final.findings.cafes
                #expect(places.allSatisfy { $0.chosen == nil && !$0.choices.contains(away) && $0.taggedMatch != away }, "\(kind)")
                if matches.contains(here) {
                    let shop = try #require(places.first, "\(kind)")
                    #expect(shop.city == town && shop.choices == [here], "\(kind)")
                }
            }
        }
    }

    @MainActor
    @Test func aRejectedRegionLeavesOnlyAnIndependentlyNamedVisitForReview() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let title = "Cedar Tab Coffee", town = "Penny Cove"
        let line = "We went to \(title) in \(town), XO."
        let link = try #require(SocialPostLink(source))
        let away = SocialMapPlace(id: "far", name: title, address: "17 Mill Way, \(town), XE 30481",
                                  latitude: 4, longitude: 2, coffeeCategory: true, locality: town)
        for channel in ["caption", "speech", "frame", "subtitles"] {
            let observation = SocialEvidence(kind: channel == "frame" ? .frame : .speech, position: 2, text: line)
            var page = try tiktok(["desc": channel == "caption" ? line : "Coffee break"])
            if channel == "subtitles" { page.subtitles = URL(string: movie) }
            let input = page
            var terms = [String]()
            let reader = SocialDeviceReader(load: { _ in input },
                subtitles: { _ in channel == "subtitles" ? [observation] : [] },
                searchVenue: { terms.append($0); return [away] }, inspect: { _ in
                    let media = channel == "speech" || channel == "frame"
                    return .init(evidence: media ? [observation] : [], framesDecoded: 2)
                })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(terms == ["\(title), \(town)"], "\(channel)")
            let shop = try #require(result.findings.cafes.first, "\(channel)")
            #expect(shop.name == title && shop.city == town && shop.tag?.regionCode == "XO", "\(channel)")
            #expect(shop.choices.isEmpty && shop.chosen == nil && shop.differentDistrict == nil)
            #expect(shop.directoryChecked == true && !shop.awaitsLookup && shop.requiresLocationConfirmation == true, "\(channel)")
            var ticket = SocialTicket(owner: "guest", source: source, findings: result.findings)
            ticket.confirm(.whenReady)
            #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        }
        let otherCity = SocialMapPlace(id: "other", name: title,
                                       address: "4 View Rd, \(town), Downham, XO 91214",
                                       latitude: 4, longitude: 1, coffeeCategory: true,
                                       locality: "Downham", district: town)
        let caption = try tiktok(["desc": line])
        for matches in [[otherCity], [away, otherCity]] {
            let reader = SocialDeviceReader(load: { _ in caption }, searchVenue: { _ in matches },
                                            inspect: { _ in .init(framesDecoded: 2) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let shop = try #require(result.findings.cafes.first)
            #expect(shop.name == title && shop.city == town && shop.tag?.regionCode == "XO")
            #expect(shop.directoryChecked == true && !shop.awaitsLookup && !shop.hasAddressToReview && shop.chosen == nil)
        }
        for message in ["We never went to \(title) in \(town), XO.", line + " Don't share this location.",
                        line + " We went to a different cafe instead."] {
            let input = try tiktok(["desc": message])
            let reader = SocialDeviceReader(load: { _ in input }, searchVenue: { _ in [away] },
                                            inspect: { _ in .init(framesDecoded: 2) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.isEmpty, "\(message)")
        }
    }

    @MainActor
    @Test func aConflictingRegionForTheSameTownCannotConfirmAnEarlyListing() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let title = "Linen Star Cafe", town = "North Glen"
        let original = "We visited \(title) in \(town), XZ."
        let link = try #require(SocialPostLink(source))
        let originalListing = SocialMapPlace(id: "first", name: title, address: "13 Rose Rd, \(town), XZ 12487",
                                             latitude: 3, longitude: 9, coffeeCategory: true, locality: town)
        for (extra, conflict) in [("Correction: we meant \(town), XY.", true),
                                  ("We visited \(title) in \(town), XY.", true),
                                  ("We visited Atlas \(title) in \(town), XY.", false),
                                  ("Another stop in West \(town), XY.", false), ("We were there in May, XY.", false),
                                  ("My favorite place in \(town), XZ.", false), ("Other notes: XY.", false)] {
            for inCaption in [false, true] {
                let post = try tiktok(["desc": inCaption ? original + " " + extra : original])
                let items = inCaption ? [] : [SocialEvidence(kind: .frame, position: 4, text: extra)]
                let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in [originalListing] },
                                                inspect: { _ in .init(evidence: items, framesDecoded: 2) })
                let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                var ticket = SocialTicket(owner: "guest", source: source, findings: first.findings)
                if first.stage == .caption { ticket.media = .preview }
                ticket.confirm(.whenReady)
                if first.stage == .caption { ticket.finishPost(final.findings, rejected: final.rejected) }
                if conflict {
                    #expect(final.findings.cafes.map(\.name) == [title] && final.rejected.conflictingLocation, "\(extra)")
                    #expect(ticket.findings.cafes.map(\.name) == [title], "\(extra)")
                    #expect(final.findings.cafes.allSatisfy { $0.choices.isEmpty && $0.taggedMatch == nil }, "\(extra)")
                    #expect(ticket.findings.cafes.allSatisfy { $0.choices.isEmpty && $0.chosen == nil }, "\(extra)")
                    #expect(ticket.readyIDs(automatic: true).isEmpty)
                } else {
                    #expect(!final.rejected.conflictingLocation, "\(extra)")
                }
            }
        }
    }

    @Test func aRegionPrintedAfterAProseAddressOnlyFiltersTheLocalReview() throws {
        let name = "Copper Lark Coffee", town = "Alder Hollow", street = "68 Willow Road"
        let country = try #require(Locale.Region.isoRegions.map(\.identifier).first { $0.count == 2 && !$0.hasPrefix("X") })
        for (ending, code) in [(", \(town), XA.", "XA"), (" in \(town),XB!", "XB"),
                               (", \(town)  ,   XC?", "XC"), (", \(town), XD, Northland.", "XD")] {
            let story = "We visited \(name). You can find them at \(street)\(ending)"
            let item = try tiktok(["desc": story])
            let clues = SocialVenueTimeline.statedStores(item, evidence: [], found: .init(), tour: false).0
            let stop = try #require(clues.first, "\(story)")
            #expect(clues.count == 1 && stop.clue.tag?.regionCode == code)
            #expect(stop.clue.directoryQuery == "\(name), \(town)")
            let local = SocialMapPlace(id: "here", name: name, address: "\(street), \(town), \(code) 12789, Northland",
                                       latitude: 4, longitude: 5, coffeeCategory: true, locality: town)
            var other = local
            other.id = "other"
            other.address = "\(street), \(town), \(country) 12789, \(code)"
            #expect(stop.checked([other]) == nil)
            let row = try #require(stop.checked([other, local]))
            #expect(row.choices == [local] && row.requiresLocationConfirmation == true && row.chosen == nil)
            var ticket = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [row], credit: item.credit))
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)

            // A bare country in a listing can still be reviewed, but
            // it cannot stand in for a different printed region.
            other.address = "\(street), \(town), \(country)"
            let ambiguous = try #require(stop.checked([other]))
            #expect(ambiguous.choices == [other] && ambiguous.taggedMatch == nil && ambiguous.chosen == nil)
        }
    }

    @Test func repeatedProseAddressesKeepOnlyAConsistentAdjacentCode() throws {
        let visit = "We visited Silver Oak Cafe. You can find them at 49 Ash Road, Willow Ridge"
        let bare = visit + ".", coded = visit + ", XE."
        for (first, next) in [(bare, coded), (coded, bare), (coded, coded)] {
            let item = try tiktok(["desc": first])
            let frames = [SocialEvidence(kind: .frame, position: 1, text: next)]
            let stops = SocialVenueTimeline.statedStores(item, evidence: frames, found: .init(), tour: false).0
            #expect(stops.count == 1 && stops.first?.clue.tag?.regionCode == "XE")
        }
        let item = try tiktok(["desc": coded])
        let conflict = [SocialEvidence(kind: .speech, position: 1, text: visit + ", XF.")]
        #expect(SocialVenueTimeline.statedStores(item, evidence: conflict, found: .init(), tour: false).0.isEmpty)
        for suffix in [". XE.", ", xe.", ", Xe.", ", XER.", ", XE Market.", ", Northland, XE."] {
            let post = try tiktok(["desc": visit + suffix])
            let stops = SocialVenueTimeline.statedStores(post, evidence: [], found: .init(), tour: false).0
            #expect(stops.allSatisfy { $0.clue.tag?.regionCode == nil }, "\(suffix)")
        }
    }

    @Test func aProseAddressNeedsOneEligiblePublicStopAndAConsistentTown() throws {
        let stop = "Granite Finch Coffee on 52 Violet Road."
        for story in ["Our coffee break. We stopped at " + stop,
                      "Coffee in Bay Heath. We drove to Coldfield. We visited " + stop,
                      "Coffee in Bay Heath. We skipped " + stop,
                      "Coffee in Bay Heath. My home address is 52 Violet Road. We visited Granite Finch Coffee.",
                      "Coffee in Bay Heath. Granite Finch Coffee is at 52 Violet Road. Correction, the street is wrong.",
                      "Coffee in Bay Heath. We stopped at Granite Finch Coffee. My sister lives at 52 Violet Road.",
                      "Coffee in Bay Heath. We're hiring at " + stop,
                      "A sponsored tour in Bay Heath. We visited " + stop,
                      "Coffee in Bay Heath. We went to Morning Coffee on 52 Violet Road."] {
            let item = try tiktok(["desc": story])
            let (clues, _) = SocialVenueTimeline.statedStores(item, evidence: [], found: .init(), tour: false)
            #expect(clues.allSatisfy { $0.street.isEmpty && $0.city != "Bay Heath" }, "\(story)")
        }
    }

    @Test func aSeparateIntroCanIdentifyAVisitBesideARecipe() throws {
        let drink = "Lemon Latte\n1 shot espresso\n2 tsp lemon syrup\n120 ml milk\nStir until smooth."
        let found = SocialReader.read(source: source, caption: drink)
        #expect(found.recipes.count == 1)
        let item = try tiktok(["desc": drink])
        let name = "Blue Granite Cafe"
        let title = "\(name)\nLantern Hill, MO"
        let listing = SocialMapPlace(id: "local", name: name, address: "34 Vine Lane, Lantern Hill",
                                     latitude: 40, longitude: -88, coffeeCategory: true, locality: "Lantern Hill")
        for (kind, copy) in [(SocialEvidence.Kind.frame, "Today's coffee stop\n" + title),
                             (.speech, "We visited \(name).\nLantern Hill, MO")] {
            let blocks = [SocialEvidence(kind: kind, position: 2, text: copy)]
            let (clues, _) = SocialVenueTimeline.statedStores(item, evidence: blocks, found: found, tour: false)
            let clue = try #require(clues.first)
            #expect(clues.count == 1 && clue.clue.directoryQuery == "\(name), Lantern Hill")
            #expect(clue.checked([]) == nil)
            let option = try #require(clue.checked([listing]))
            #expect(option.choices == [listing] && option.chosen == nil)
        }
        for lead in ["Music credit", "Coffee in Red Brook", "Coffee sponsorship", "I sell coffee beans",
                     "I'm not at", "Product review", "Try this recipe", "Coffee shop job listing"] {
            let blocks = [SocialEvidence(kind: .frame, position: 2, text: lead + "\n" + title)]
            let (clues, _) = SocialVenueTimeline.statedStores(item, evidence: blocks, found: found, tour: false)
            #expect(clues.isEmpty, "\(lead)")
        }
    }

    @Test func aPrintedRegionSeparatesNamesakesWithoutExpandingTheQuery() throws {
        let name = "Clover Loom Coffee", town = "Asterhaven"
        let item = try tiktok(["desc": "Coffee day."])
        let place = SocialMapPlace(id: "here", name: name, address: "87 Quill Road, \(town), XA 12345, Northland",
                                   latitude: 1, longitude: 2, coffeeCategory: true, locality: town)
        var other = place
        other.id = "other"
        other.address = "87 Quill Road, \(town), XB 98765, Northland"
        var unknown = place
        unknown.id = "missing"
        unknown.address = "86 Elm Road, \(town)"
        for (kind, caption) in [(SocialEvidence.Kind.frame, "Today's coffee stop\n\(name)\n\(town), XA"),
                                (.speech, "We visited \(name).\n\(town), XA")] {
            let clue = try #require(SocialVenueTimeline.statedStores(
                item, evidence: [.init(kind: kind, position: 1, text: caption)], found: .init(), tour: false
            ).0.first)
            #expect(clue.clue.directoryQuery == "\(name), \(town)")
            #expect(clue.checked([other]) == nil)
            let match = try #require(clue.checked([other, place, unknown]))
            #expect(match.choices == [place, unknown])
            #expect(match.chosen == nil && match.taggedMatch == nil)
        }
    }

    @Test func regionalCluesSurviveRereadsAndLegacyCardsRemainUsable() throws {
        let name = "Night Reed Cafe", town = "Hillmere"
        let item = try tiktok()
        let bare = try #require(SocialCafeTag.addressCard([name, town], city: nil, coffeeContext: true))
        var local = try #require(SocialCafeTag.addressCard([name, town + ", XC"], city: nil, coffeeContext: true))
        let right = SocialMapPlace(id: "r", name: name, address: "2 Quill Road, \(town), XC",
                                   latitude: 1, longitude: 2, coffeeCategory: true, locality: town)
        var wrong = right
        wrong.id = "w"
        wrong.address = "2 Quill Road, \(town), XD"
        var early = try JSONDecoder().decode(SocialCafe.self, from: JSONEncoder().encode(bare))
        early.resolve([wrong, right])
        local.resolve([wrong, right])
        #expect(early.choices == [wrong, right])
        #expect(local.choices == [right])
        for (start, next) in [(early, local), (local, early)] {
            let original = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [start], credit: item.credit))
            var merged = original
            merged.checkVideo(.init(findings: .init(cafes: [next], credit: item.credit), stage: .video), against: original)
            #expect(merged.findings.cafes.count == 1)
            let copy = try #require(merged.findings.cafes.first)
            #expect(copy.id == start.id && copy.choices == [right])
            var decoded = try JSONDecoder().decode(SocialCafe.self, from: JSONEncoder().encode(copy))
            decoded.resolve([wrong])
            #expect(decoded.choices.isEmpty && decoded.taggedMatch == nil)
            decoded.choose(wrong)
            #expect(decoded.chosen == wrong)
        }
    }

    @MainActor
    @Test func regionDoesNotOverruleDistrictOrTurnCountryIntoRegion() async throws {
        let name = "Golden Reed Coffee", town = "Port Étincelle", district = "North Loop"
        var clue = try #require(SocialCafeTag.addressCard([name, "18 Jetty Street", "\(district), \(town), XE"], city: nil, coffeeContext: true))
        let good = SocialMapPlace(id: "r", name: name, address: "18 Jetty St, North Loop, Port Etincelle, XE 14151, XF",
                                  latitude: 1, longitude: 2, coffeeCategory: true, locality: town, district: district)
        var bad = good
        bad.id = "other"
        bad.address = "18 Jetty St, North Loop, Port Etincelle, XF 65999, XE"
        var spelled = good
        spelled.id = "spelled"
        spelled.address = "18 Jetty St, North Loop, Port Etincelle, Evergreen 14151, XF"
        let result = try await SocialMapLookup.matches(for: clue) { query in
            #expect(query == "\(name), \(district), \(town)")
            return [bad, good, spelled]
        }
        #expect(result == [good, spelled])
        bad.district = "Wrong ward"
        clue.resolve([bad])
        #expect(clue.differentDistrict == nil && clue.choices.isEmpty)
    }

    @MainActor
    @Test func aRegionConflictAppliesEvenToAnAlternateName() async throws {
        let name = "Moon Plum Cafe", town = "Sylvendale", street = "27 Rise Road"
        let photoTag = try #require(SocialCafeTag.instagram(
            ["name": name, "city": "\(town), XK", "address": street], caption: "#cafemoonplum"
        )?.cafe)
        let movieTag = try #require(SocialCafeTag.read(
            ["name": name, "city": town, "address": "\(street), \(town), XK", "ttTypeNameTiny": "Coffee shop"],
            caption: "#cafemoonplum"
        ))
        for shop in [photoTag, movieTag] {
            let other = SocialMapPlace(id: "other", name: name, address: "\(street), \(town), XL",
                                       latitude: 3, longitude: 2, coffeeCategory: true, locality: town)
            var alias = other
            alias.id = "local"
            alias.address = "\(street), \(town), XK"
            alias.name = "Cafe Moon Plum"
            var requests = [String]()
            let results = try await SocialMapLookup.matches(for: shop) { query in
                requests.append(query)
                return requests.count == 1 ? [other] : [other, alias]
            }
            #expect(requests == ["\(name), \(town)", "\(alias.name), \(town)"])
            #expect(results == [alias])
        }
    }

    @Test func repeatedRegionCardsCannotReplaceOneAnotherByOrder() throws {
        let name = "Moon Plum Cafe", town = "Sylvendale"
        let item = try tiktok(["desc": "Coffee outing"])
        let before = "\(name)\n\(town), XK"
        let after = "\(name)\n\(town), XL"
        let other = SocialMapPlace(id: "other", name: name, address: "27 Rise Road, \(town), XL",
                                   latitude: 3, longitude: 2, coffeeCategory: true, locality: town)
        for texts in [[before, "\(name)\n\(town)"], ["\(name)\n\(town)", before], [before, before]] {
            let evidence = texts.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element) }
            var parsed = SocialFindings()
            SocialVenueTimeline.refine(&parsed, post: item, evidence: evidence)
            var shop = try #require(parsed.cafes.first)
            shop.resolve([other])
            #expect(shop.choices.isEmpty)
        }
        for texts in [[before, after], [after, before]] {
            let evidence = texts.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element) }
            var parsed = SocialFindings()
            SocialVenueTimeline.refine(&parsed, post: item, evidence: evidence)
            #expect(parsed.cafes.isEmpty)
        }
    }

    @MainActor
    @Test func newLocalCodeInvalidatesThePriorAttemptEvenThoughTheQueryIsUnchanged() async throws {
        let name = "Thread & Sky Coffee", town = "Brookmere"
        var clue = try #require(SocialCafeTag.addressCard([name, town], city: nil, coffeeContext: true))
        let precise = try #require(SocialCafeTag.addressCard([name, "\(town), XA"], city: nil, coffeeContext: true))
        let wrong = SocialMapPlace(id: "w", name: name, address: "54 Amber St, \(town), XB",
                                   latitude: 1, longitude: 2, coffeeCategory: true, locality: town)
        var delivered = [[String]]()
        await SocialMapLookup.lookupPending(current: { [clue] }, search: { _ in [wrong] }) { _, hits in
            delivered.append((hits ?? []).map(\.id))
            clue.tag = precise.tag
            return true
        }
        #expect(delivered == [["w"], []])
    }

    @Test func malformedRegionMetadataCannotStartADirectorySearch() throws {
        var shop = try #require(SocialCafeTag.addressCard(["Snow Jar Cafe", "Lowness, XF"], city: nil, coffeeContext: true))
        shop.tag?.regionCode = "XY, private note"
        #expect(shop.directoryQuery == nil)
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [shop]))
        ticket.confirm(.review)
        #expect(!ticket.valid)
    }

    @Test func aLaterRegionCardRechecksTheVisibleChoice() throws {
        let name = "Silver Nib Coffee", town = "Grovehaven"
        let item = try tiktok(["desc": "Coffee outing"])
        var prior = try #require(SocialCafeTag.addressCard([name, town], city: nil, coffeeContext: true))
        prior.tip = "Try the tea"
        let wrong = SocialMapPlace(id: "w", name: name, address: "28 Sky Lane, \(town), XC",
                                   latitude: 3, longitude: 2, coffeeCategory: true, locality: town)
        prior.resolve([wrong])
        #expect(prior.taggedMatch == wrong)
        let evidence = SocialEvidence(kind: .frame, position: 1, text: "\(name)\n\(town), XD")
        var found = SocialFindings(cafes: [prior])
        SocialVenueTimeline.refine(&found, post: item, evidence: [evidence])
        let narrowed = try #require(found.cafes.first)
        #expect(narrowed.tip == prior.tip && narrowed.query == prior.query && narrowed.id == prior.id)
        #expect(narrowed.choices.isEmpty && narrowed.taggedMatch == nil)
    }

    @Test func aBareCountryCodeIsWeakerThanARegionBeforeAPostcodeOrCountry() throws {
        let name = "Willow Brook Cafe", town = "Amberhaven"
        var clue = try #require(SocialCafeTag.addressCard([name, "\(town), XA"], city: nil, coffeeContext: true))
        // Country identifiers can double as administrative abbreviations.
        let codes = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0 != "XA" }
        for code in codes.prefix(5) {
            let bare = SocialMapPlace(id: "country", name: name, address: "12 Elm St, \(town), \(code)",
                                      latitude: 1, longitude: 2, coffeeCategory: true, locality: town)
            var postal = bare
            postal.id = "postal"
            postal.address += " 26789"
            var explicit = bare
            explicit.id = "explicit"
            explicit.address += ", Northland"
            clue.resolve([postal, bare, explicit])
            #expect(clue.choices == [bare])
            #expect(clue.taggedMatch == nil)
            clue.selectedID = bare.id
            #expect(clue.chosen == nil)
        }
    }

    @Test func anObjectInscriptionAndATitleAreNotShopVisits() {
        for text in ["The mug reads Rosewood Cafe in North Field.", "My favorite album in North Field is Rosewood Cafe.",
                     "A coffee cup says Rosewood Cafe in North Field.", "The movie is set at Rosewood Cafe.",
                     "A job listing at Rosewood Cafe.", "My tenant is at Rosewood Cafe."] {
            #expect(SocialCafeTag.storefronts(in: text).isEmpty)
            #expect(SocialCafeTag.explicitStores(in: text).isEmpty)
        }
        for change in ["We left West Spring.", "We drove to Red Path.", "Our next town was Red Path."] {
            let text = "Coffee in West Spring. \(change) We went to Rosewood Cafe on 18 Cane Road."
            #expect(SocialVenueTimeline.visitTown(text) == nil)
        }
        #expect(SocialCafeTag.storefronts(in: "I ordered a drink at Rosewood Cafe.").count == 1)
    }

    @Test func townBelongsToTheOriginalStoreSpan() throws {
        let list = "📍1. Tu\u{0301}lip\nCOFFEE, Cedar Shore • 2. Harbor Cafe — New Vale"
        let first = try #require(list.range(of: "Túlip\nCOFFEE"))
        let last = try #require(list.range(of: "Harbor Cafe"))
        #expect(SocialVenueTimeline.statedTown(in: list, store: first) == "Cedar Shore")
        #expect(SocialVenueTimeline.statedTown(in: list, store: last) == "New Vale")
        #expect(SocialVenueTimeline.statedTown(in: list) == nil)
        let repeated = "Juniper Cafe in Pine Bluff. Juniper Cafe in Elm Basin."
        #expect(SocialVenueTimeline.statedTown(in: repeated, store: repeated.range(of: "Juniper Cafe")) == "Pine Bluff")
        #expect(SocialVenueTimeline.statedTown(in: repeated, store: repeated.range(of: "Juniper Cafe", options: .backwards)) == "Elm Basin")
        #expect(SocialVenueTimeline.statedTown(in: repeated) == nil)
    }

    @Test func townFollowsTheStoreOrAnExplicitVisit() throws {
        for (line, town) in [
            ("We stopped at Ember Coffee on Birch Street in St. Alder for a latte.", "St. Alder"),
            ("Try Ember Coffee, located in the heart of South Landing!", "South Landing"),
            ("In Stone River we found Ember Coffee.", "Stone River"),
            ("Ember Coffee. It's in Mesa del Lago.", "Mesa del Lago"),
            ("📌 Ember Coffee | 82 North Road, Fog Bay, ST", "Fog Bay"),
            ("Ember Coffee\n32 Cliff Lane\nGold Haven", "Gold Haven"),
            ("Ember Coffee\n📍 New Haven, ST", "New Haven"),
            ("Ember Coffee near the fountain in Golden Heights.", "Golden Heights"),
            ("We found Ember Coffee just outside Copper Hall in New Haven.", "New Haven"),
            ("Ember Coffee in the Shoreline district of Green Vale", "Green Vale"),
            ("Ember Coffee in the south district of Amber Ridge", "Amber Ridge"),
            ("Ember Coffee on the west side of Summer Valley", "Summer Valley"),
            ("Ember Coffee in Upper Lake on Pine Street", "Upper Lake"),
            ("Ember Coffee — coffee in South Shore", "South Shore"),
            ("Cafe: Ember Coffee\nWest Shore", "West Shore"),
            ("📍 Ember Coffee\nEast Meadow", "East Meadow"),
            ("Ember Coffee, North Basin, ST", "North Basin"),
            ("Ember Coffee in Sand Hollow ✨", "Sand Hollow"),
            ("Ember Coffee at 71 Silver Lane, Lime Vale.", "Lime Vale"),
            ("Ember Coffee: 72 Oak Road, Craft District, Light Bay", "Light Bay"),
            ("Ember Coffee, right here in South Cove", "South Cove"),
            ("We visited Ember Coffee in Alto Vista and ordered espresso.", "Alto Vista"),
            ("Ember Coffee en Valle Azul. #city", "Valle Azul")
        ] {
            let span = try #require(line.range(of: "Ember Coffee"))
            #expect(SocialVenueTimeline.statedTown(in: line, store: span) == town, "\(line)")
        }
    }

    @Test func townContextCanComeFromAnIndependentGuideOrVisit() {
        for title in ["City: Silver Harbor", "Town — Silver Harbor", "Silver Harbor coffee crawl",
                      "Our favorite cafes in Silver Harbor", "Coffee tour: Silver Harbor",
                      "We’re in Silver Harbor today.", "Cafe hopping in Silver Harbor!",
                      "Our weekend in Silver Harbor", "A day visiting Silver Harbor.",
                      "Silver Harbor\nCoffee tour", "Silver Harbor — Cafe guide",
                      "Coffee stops\nSilver Harbor", "📍 Silver Harbor, ST", "City: Silver Harbor #travel",
                      "Our favorite places for coffee in Silver Harbor.",
                      "Silver Harbor's best cafes", "Coffee guide to Silver Harbor",
                      "A day of coffee in Silver Harbor.", "A weekend trip to Silver Harbor.",
                      "Silver Harbor Cafes", "Two cafes in Silver Harbor", "City: silver harbor",
                      "Silver Harbor cafe tour\nCity: Silver Harbour"] {
            #expect(SocialVenueTimeline.statedTown(in: title)?.townKey == "silver harbor", "\(title)")
        }
        let guide = "Silver Harbor coffee tour\n1. Finch Cafe\n2. Bronze Coffee"
        #expect(SocialVenueTimeline.statedTown(in: guide, store: guide.range(of: "Finch Cafe")) == "Silver Harbor")
    }

    @Test func townRequiresOnePublicDestination() throws {
        for caption in ["Quick Coffee in River Vale", "A friend in River Vale loves coffee", "I live in River Vale",
                        "Coffee roasted in River Vale", "Walking with John Smith", "🍵 Old Quarter",
                        "City: #RiverVale", "City: @RiverVale", "City: RiverVale.example", "City: River Vale.example",
                        "City: New District", "City: Not Available", "A day with Alan Dean in Silver Harbor",
                        "Coffee tour in Red Hill and Green Bay", "Coffee tour: Red Hill\nCity: Green Bay"] {
            #expect(SocialVenueTimeline.statedTown(in: caption) == nil, "\(caption)")
        }
        for line in ["Flint Cafe in the middle of town", "Flint Cafe in West District", "Flint Cafe in Full Bloom",
                     "Flint Cafe in Elm Bay or Red Bluff", "Flint Cafe, my home address is 3 Fox Lane, Oak Bay",
                     "I work at Flint Cafe in Lake View", "Flint Cafe in Oak Bay\nCity: East Pine",
                     "Flint Cafe in @OakBay", "Flint Cafe in #OakBay", "Flint Cafe\nJane Smith",
                     "Flint Cafe and a friend in Elm City", "Flint Cafe via 21 High Road",
                     "Flint Cafe • Other Coffee", "Flint Cafe in Green Park neighborhood",
                     "Flint Cafe in Silver Harbor.example", "Flint Cafe, Location Withheld",
                     "Flint Cafe in Pine Bay and in Willow Harbor", "Flint Cafe near a friend in Golden Heights",
                     "Flint Cafe, Joan Bloom", "Flint Cafe — Jon Miller", "Flint Cafe in April",
                     "Flint Cafe, 321 Pine Road\n\nJoan Bloom", "Flint Cafe in Maple Ridge, or Cedar Vale",
                     "Flint Cafe\n\n12 River Road\nCedar Vale", "Flint Cafe, 81 Bay Lane, No Parking",
                     "1. Hazel Coffee\nCity: Elm Coast\n2. Flint Cafe", "Flint Cafe in the spring",
                     "Flint Cafe in East Lake. It’s actually in West Meadow."] {
            let span = try #require(line.range(of: "Flint Cafe"))
            #expect(SocialVenueTimeline.statedTown(in: line, store: span) == nil, "\(line)")
        }
    }

    @Test func townCannotComeFromAReferenceOrAConflictingContext() throws {
        for row in ["Cedar Cafe in North Lake. Do not share this location.", "Cedar Cafe in Silver Falls. City: Oak and Ash",
                    "@Creator Cedar Cafe in West Valley\nCity: East Valley", "Cedar Cafe in Park Hill, in North Lake",
                    "Cedar Cafe in East Valley. Don’t share my address.", "Cedar Cafe in East Valley / West Valley",
                    "Cedar Cafe, City Unavailable", "Cedar Cafe in Person", "Cedar Cafe in Cool Bay\u{E000}",
                    "Cedar Cafe in Elm Hall" + String(repeating: " ", count: 8192)] {
            let span = try #require(row.range(of: "Cedar Cafe"))
            #expect(SocialVenueTimeline.statedTown(in: row, store: span) == nil, "\(row.prefix(60))")
        }
        for heading in ["Our Favorite Cafes", "Visiting Jordan Lee", "Five Coffee Stops", "Our top three coffee spots", "Best Coffee Shops",
                        "Coffee tour in Lake Ave and Ash Bay", "City: Birch Harbor\nCity: Pine Harbor or Elm"] {
            #expect(SocialVenueTimeline.statedTown(in: heading) == nil, "\(heading)")
        }
        let row = "City: Lake Bay\nCedar Cafe"
        #expect(SocialVenueTimeline.statedTown(in: row, store: row.startIndex..<row.startIndex) == nil)
    }

    private let source = "https://www.tiktok.com/t/FirstPost"
    private let post = "https://www.tiktok.com/@baker/video/742"
    private let reel = "https://www.instagram.com/reels/AnotherReel"

    #if MUGSHOT_ON_DEVICE_POSTS
    @Test func aNewShareCanStartOnThePhoneWithoutPairingOrARegisteredLink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        #expect(inbox.reader(owner: "guest") == nil)
        for url in [source, post, reel] {
            let ticket = SocialTicket(owner: "guest", source: url, findings: .init())
            #expect(SocialPostRequest(ticket, inbox: inbox) == nil)
            #expect(SocialPostRequest(ticket, inbox: inbox, directShare: true) != nil)
        }
    }
    #endif

    private let movie = "https://v13-webapp-prime.us.tiktok.com/video/part?expires=123"
    private let igMovie = "https://scontent-east1-2.cdninstagram.com/o1/movie.mp4"
    private let text = "Orchard Latte. Ingredients: - 100 ml milk - 1 tsp honey 1. Steam the milk. 2. Stir in honey."
    private typealias Fields = [String: Any]

    @Test func aCancelledRequestNeverBecomesAnUnverifiedCaptionOrAnotherPhoto() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let host = SocialHostEvidence(caption: text, evidence: [], incomplete: false)
        let cancelled = SocialDeviceReader(load: { _ in throw URLError(.cancelled) }, host: host,
                                           inspect: { _ in Issue.record("Unexpected inspection"); return .init() })
        await #expect(throws: URLError.self) {
            try await cancelled.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        }
        let images = (1...3).map { ["imageURL": ["urlList": [image + "&page=" + String($0)]]] }
        let post = try tiktok(["imagePost": ["images": images]], photo: true)
        let last = try #require(post.album?.pages.last ?? nil)
        for fault in [CancellationError() as Error, RecipeImportError.changedAccount, URLError(.cancelled)] {
            let reader = SocialDeviceReader(load: { _ in post }, photo: { url, _ in
                if url == last { Issue.record("A cancelled pass requested another pair of pages") }
                throw fault
            }, inspect: { _ in Issue.record("Unexpected movie"); return .init() })
            do {
                _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                Issue.record("A cancelled album produced findings")
            } catch {
                #expect(type(of: error) == type(of: fault))
            }
        }
    }

    @Test func droppedDescriptionFieldsCannotUpgradeTheSameCaptionToAnAutomaticSave() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let written = "Recipe: Berry cold brew\n140 ml cold brew\n10 ml berry syrup\nStir over ice."
        for size in [901, 2049] {
            let alt = String(repeating: "a", count: size)
            let tt = try tiktok(["desc": written, "altText": alt])
            let ig = try instagram(["caption": ["text": written], "accessibility_caption": alt])
            for (post, address) in [(tt, source), (ig, reel)] {
                if size > 2048 { #expect(post.accessibilityText == nil) }
                let link = try #require(SocialPostLink(address))
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in .init(framesDecoded: 4) })
                let reading = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(reading.findings.incomplete && reading.findings.recipes.count == 1)
                var ticket = SocialTicket(owner: "guest", source: address, findings: .init())
                ticket.requestPreview()
                ticket.readOnDevice = true
                ticket.finishPost(reading.findings)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aVerifiedPageMustStayBoundWhenOnlyItsMediaTimesOut() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        let album = try tiktok(["imagePost": ["images": [entry]], "desc": ""], photo: true)
        let film = try tiktok(["desc": "This weekend."])
        for (first, other) in [(film, album), (album, film)] {
            let reader = SocialDeviceReader(load: { _ in first },
                                            photo: { _, _ in throw URLError(.timedOut) },
                                            inspect: { _ in throw URLError(.timedOut) })
            var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
            ticket.requestPreview()
            ticket.readOnDevice = true
            let original = try inbox.submitSocial(ticket)
            var next = original
            do {
                _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, attempt: original)
                Issue.record("A missing file claimed a result")
            } catch {
                next.interruptRead(error)
            }
            let stored = try inbox.replaceSocial(next)
            #expect(stored.waitingForConnection && stored.findings.isEmpty && stored.valid)
            #expect(stored.findings.credit == first.credit)
            #expect(stored.readyIDs(automatic: true).isEmpty)
            let changed = SocialDeviceReader(load: { _ in other },
                                             photo: { _, _ in Issue.record("Read another album"); return Data() },
                                             inspect: { _ in Issue.record("Read another movie"); return .init() })
            await #expect(throws: RecipeImportError.unreadable) {
                try await changed.read(link, owner: "guest", inbox: inbox, finalOnly: true, matching: stored.findings.credit)
            }
            var finished = stored
            finished.interruptRead(URLError(.networkConnectionLost))
            #expect(finished.valid && finished.action == .linkOnly && finished.findings.credit == first.credit)
            try inbox.discardSocial(stored)
        }
    }

    private func page(_ payload: Fields, tiktok: Bool = true) throws -> Data {
        let raw = try JSONSerialization.data(withJSONObject: payload)
        let id = tiktok ? "__UNIVERSAL_DATA_FOR_REHYDRATION__" : "data"
        let inline = String(decoding: raw, as: UTF8.self)
        return Data("<html><script type=\"application/json\" id=\"\(id)\">\(inline)</script></html>".utf8)
    }

    private func tiktok(_ changes: Fields = [:], status: Int = 0, photo: Bool = false) throws -> SocialPublicPost {
        let video: Fields = ["duration": 30, "bitrateInfo": [
            ["CodecType": "h264", "PlayAddr": ["DataSize": "9000", "UrlList": [movie]]]
        ]]
        var item: Fields = [
            "author": ["uniqueId": "baker", "privateAccount": false], "id": "742",
            "privateItem": false, "secret": false, "video": video, "desc": text
        ]
        item.merge(changes, uniquingKeysWith: { _, new in new })
        let detail: Fields = ["statusCode": status, "itemInfo": ["itemStruct": item]]
        let data = try page(["__DEFAULT_SCOPE__": ["webapp.video-detail": detail]])
        let target = photo ? post.replacingOccurrences(of: "/video/", with: "/photo/") : post
        return try SocialPublicPost.parse(data, for: #require(SocialPostLink(target)), requested: #require(SocialPostLink(source)))
    }

    @MainActor
    @Test func theCaptionCannotReintroduceAnUnrelatedCategoryButAnotherShopCanQualify() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let label = "North Beacon"
        let poi = ["name": label, "city": "Winslow", "address": "25 Port Lane"]
        for nearby in [false, true] {
            let caption = "📍\(label), Winslow\nI took my coffee here before the tour." +
                (nearby ? "\n📍Westgate Coffee, Winslow" : "")
            let clip = try tiktok(["desc": caption, "poi": poi.merging(["ttTypeNameTiny": "Science Center"]) { $1 }])
            let video = try instagram(["caption": ["text": caption],
                                       "location": poi.merging(["category_name": "Science Center"]) { $1 }])
            for (address, item) in [(source, clip), (reel, video)] {
                let link = try #require(SocialPostLink(address))
                var queries: [String] = []
                let reader = SocialDeviceReader(load: { _ in item }, searchVenue: { queries.append($0); return [] },
                                                inspect: { _ in .init(evidence: [], framesDecoded: 2) })
                for finalOnly in [false, true] {
                    let reading = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: finalOnly)
                    #expect(reading.findings.cafes.map(\.name) == (nearby ? ["Westgate Coffee"] : []))
                }
                #expect(!queries.contains { $0.contains(label) })
            }
        }
    }

    /// Hold both URLs and authors fixed. Switch where the only usable
    /// evidence appears and change the facts between independent reads.
    /// Neither a fixture address nor a previous answer can satisfy this.
    @Test @MainActor func answersFollowTheEvidenceWhenTheSameLinksDescribeDifferentPosts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        enum Input: CaseIterable { case caption, audio, subtitle, frame, description, cover, nothing }
        for (i, channel) in Input.allCases.enumerated() {
            let stem = ["Larch", "Oak", "Sycamore", "Elm", "Poplar", "Ash", "Fir"][i]
            let cafe = "\(stem) Pier Coffee"
            let town = "\(stem) Vale"
            let number = 13 + i * 7
            let visit = "We stopped at \(cafe) in \(town)."
            let recipe = "\(stem) Latte\n\(number) ml honey syrup\n140 ml milk\nStir the syrup into the milk."
            for (url, mediaURL) in [(source, movie), (reel, igMovie)] {
                let link = try #require(SocialPostLink(url))
                for drink in [false, true] {
                    let clue = drink ? recipe : visit
                    let caption = channel == .caption ? clue : "A quiet afternoon."
                    var post = try url == source ? tiktok(["desc": caption]) : instagram(["caption": ["text": caption]])
                    if channel == .description { post.accessibilityText = clue }
                    if channel == .cover { post.cover = URL(string: mediaURL) }
                    if channel == .subtitle { post.subtitles = URL(string: mediaURL) }
                    let input = post
                    let row = SocialEvidence(kind: channel == .frame ? .frame : .speech, position: 2 + i * 3, text: clue)
                    let samples = channel == .audio || channel == .frame ? [row] : []
                    let reader = SocialDeviceReader(load: { _ in input },
                        subtitles: { _ in channel == .subtitle ? [row] : [] },
                        cover: { _ in channel == .cover ? clue : nil }, searchVenue: { query in
                            #expect(!drink && channel != .nothing && query == "\(cafe), \(town)")
                            return [.init(id: "candidate", name: cafe, address: "\(number) Ferry Rd, \(town)",
                                          latitude: 45, longitude: -72, coffeeCategory: true)]
                        }, inspect: { _ in .init(evidence: samples, framesDecoded: 30) })
                    let found = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
                    let context = "\(url), \(channel), drink = \(drink)"
                    if channel == .nothing {
                        #expect(found.isEmpty, "\(context)")
                    } else if drink {
                        #expect(found.cafes.isEmpty && found.recipes.count == 1, "\(context)")
                        let part = found.recipes.first?.drink
                        #expect(part?.name == "\(stem) Latte", "\(context)")
                        #expect(part?.items.map(\.amount) == [Double(number), 140], "\(context)")
                        #expect(part?.items.map(\.unit) == ["ml", "ml"] && part?.steps.count == 1, "\(context)")
                    } else {
                        #expect(found.recipes.isEmpty && found.cafes.map(\.name) == [cafe], "\(context)")
                        #expect(found.cafes.first?.city == town && found.cafes.first?.chosen == nil, "\(context)")
                    }
                }
            }
        }
    }

    @Test func anExplicitShopAndItsLocalityCanBeInTheCaptionCoverOrDescription() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        for clue in ["☕️ Copperline Coffee, Eastlow",
                     "☕️ Copperline Coffee\n📍Bridge End, Eastlow",
                     "Copperline Coffee\n📍 Eastlow", "You can see the sign “Copperline Coffee, Eastlow”.",
                     "At Copperline Coffee, Eastlow. This is by the east window."] {
            for channel in ["caption", "cover", "description"] {
                var item = try tiktok(["desc": channel == "caption" ? "Sunny outside!\n\(clue)" : "A table in the sun."])
                if channel == "description" { item.accessibilityText = clue }
                if channel == "cover" { item.cover = URL(string: movie) }
                let fixture = item
                let reader = SocialDeviceReader(load: { _ in fixture }, cover: { _ in clue },
                                                inspect: { _ in .init(evidence: [], framesDecoded: 1) })
                let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(answer.findings.cafes.map(\.name) == ["Copperline Coffee"], "\(channel): \(clue)")
                guard let shop = answer.findings.cafes.first else { continue }
                #expect(shop.city == "Eastlow" && shop.area == (clue.contains("Bridge End") ? "Bridge End" : ""))
                #expect(shop.chosen == nil && answer.signs.isEmpty)
            }
        }
    }

    @Test func narrationAndSlideIntroductionsCanSupplyATourLocation() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let names = ["Ridgeline Coffee", "Tabletop Cafe", "Pepperwood Roasters"]
        let places = names.enumerated().map { index, name in
            SocialMapPlace(id: String(index), name: name, address: "\(index + 1) North St, Oak Point",
                           latitude: 39, longitude: -90, coffeeCategory: true, locality: "Oak Point")
        }
        for channel in [SocialEvidence.Kind.frame, .speech] {
            let tour = channel == .frame
                ? ["Three coffee shops for your visit in Oak Point"] + names.enumerated().map { "0\($0.offset + 1) / \($0.element)" }
                : ["When you go to Oak Point, these are my favorite cafes.",
                   "Our first stop was Ridgeline Coffee.", "We walked over to Tabletop Cafe.",
                   "The last stop is Pepperwood Roasters by the park."]
            let evidence = tour.enumerated().map { SocialEvidence(kind: channel, position: 7 * $0.offset, text: $0.element) }
            let item = try tiktok(["desc": "What a great weekend!"])
            let reader = SocialDeviceReader(load: { _ in item }, searchVenue: { _ in places },
                                            inspect: { _ in .init(evidence: evidence, framesDecoded: 5) })
            let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(answer.findings.cafes.map(\.name) == names, "\(channel)")
            #expect(answer.findings.cafes.allSatisfy { $0.chosen == nil && $0.city == "Oak Point" })
        }
    }

    @Test func aNeighborhoodOnScreenCannotBeOverriddenByOneStreetOrByABranchElsewhere() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let item = try tiktok(["desc": "Morning walk", "poi": [
            "name": "Turnstile Coffee", "address": "20 Wren Street", "city": "Crow River",
            "ttTypeNameTiny": "Coffee Shop"]])
        let reader = SocialDeviceReader(load: { _ in item }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 1, text: "📍 Turnstile Coffee\nBlack Rock, Crow River")],
                  framesDecoded: 1)
        })
        let link = try #require(SocialPostLink(source))
        let earlier = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        var shop = try #require(final.findings.cafes.first)
        #expect(shop.area == "Black Rock" && shop.tag?.street == "20 Wren Street")
        let corner = SocialMapPlace(id: "one", name: shop.name, address: "20 Wren St, Crow River",
                                    latitude: 37, longitude: -87, coffeeCategory: true,
                                    locality: "Crow River", district: "Dock East")
        var other = corner
        other.id = "two"
        other.address = "49 Wren St, Crow River"
        other.district = "Black Rock"
        shop.resolve([corner, other])
        #expect(shop.taggedMatch == nil && shop.chosen == nil && shop.differentDistrict == corner)
        var sheet = SocialTicket(owner: "guest", source: source, findings: earlier.findings)
        let first = sheet
        sheet.checkVideo(final, against: first)
        #expect(sheet.findings.cafes.first?.area == "Black Rock")
    }

    private var taggedShop: Fields {
        ["name": "Studio Orchard Caf\u{e9}", "city": "River City",
         "address": "Birch Lane 27, Forest Hill, North Ward, 48800 River City, RC",
         "ttTypeNameTiny": "Coffee Shop", "category": "Food and Drink", "id": "45559001"]
    }

    private let placeCaption = "Studia Orchard Cafe in Forest Hill is also a guesthouse 🦢 #daily #cafeorchard"
    private let descriptionOnly = "I think I just found the prettiest cafe in River City. More than a cafe, it felt like a gallery."

    private var cityTag: Fields {
        ["name": "Pine Harbor", "ttTypeNameTiny": "City", "city": "", "address": "State, Country", "id": "554433"]
    }

    private var cityShop: SocialMapPlace {
        .init(id: "match", name: "Cafe Blue Finch", address: "82 Oak St, Pine Harbor, ME 04000, United States",
              latitude: 44, longitude: -70, coffeeCategory: true)
    }

    @Test @MainActor func aCityPinAndSplitSubtitlesOrASignCanIdentifyOneCafeForConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": "Try this cafe for a latte! #coffee", "poi": cityTag])
        let link = try #require(SocialPostLink(source))
        let correct = cityShop
        let opening = SocialEvidence(kind: .frame, position: 4,
            text: "ORDER HERE\nright down the road at Cafe\nBlue Finch on Oak Street in\nPine Harbour.")
        let sign = SocialEvidence(kind: .frame, position: 13, text: "cafe blue finch\nthey roast their own beans")
        let speech = SocialEvidence(kind: .speech, position: 0,
            text: "Try a latte at Cafe Blue Finch on Oak Street in Pine Harbour. My favorite nearby!")
        for evidence in [[opening, sign, speech], [opening], [sign], [speech]] {
            var queries: [String] = []
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                queries.append(query)
                return [correct]
            }, inspect: { _ in .init(evidence: evidence, framesDecoded: 5) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(queries.map(\.placeWords) == ["cafe blue finch pine harbor"])
            #expect(result.findings.cafes.count == 1 && result.findings.recipes.isEmpty)
            var ticket = SocialTicket(owner: "guest", source: source, findings: result.findings)
            let cafe = try #require(ticket.taggedCafe)
            #expect(cafe.tag?.cityOnly == true && cafe.chosen == nil && cafe.requiresLocationConfirmation == true)
            if let frame = evidence.first(where: { $0.kind == .frame }) {
                #expect(result.signs[cafe.name] == (frame.position == 4 ? "Name on screen · 0:04" : "Name on screen · 0:13"))
            } else {
                #expect(result.signs.isEmpty)
            }
            #expect(!result.findings.incomplete && ticket.taggedPlaceToConfirm == correct)
            var deferred = ticket
            deferred.confirm(.whenReady)
            #expect(deferred.readyIDs(automatic: true).isEmpty)
            ticket.confirmTaggedPlace(correct)
            #expect(ticket.valid && ticket.selectedIDs == [cafe.id])
            let encoded = String(decoding: try JSONEncoder().encode(ticket), as: UTF8.self)
            #expect(!encoded.contains("554433") && !encoded.contains("ORDER HERE") && !encoded.contains("roast their own"))
        }
    }

    @Test @MainActor func aCityPinAndWrittenNameCanPreviewBeforeVideoOnEitherPlatform() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let caption = "Cafe Blue Finch #coffee"
        let correct = cityShop
        let tik = try tiktok(["desc": caption, "poi": cityTag])
        let ig = try instagram(["location": ["name": "Pine Harbor", "category_name": "City"], "caption": ["text": caption]])
        for (url, clip) in [(source, tik), (reel, ig)] {
            let link = try #require(SocialPostLink(url))
            var lookups = 0
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                lookups += 1
                return [correct]
            }, inspect: { _ in .init(framesDecoded: 2) })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(first.stage == .caption && first.findings.cafes.first?.taggedMatch == correct)
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.stage == .video && checked.findings.cafes.first?.taggedMatch == correct)
            #expect(lookups == 1)
        }
    }

    @Test @MainActor func decoratedTradeNamesUseTheCityPinButDoNotSelectABranch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let shop = cityShop
        let caption = "🌿 Cafe Blue Finch 🥐✨\nGreat for reading with a latte."
        let tik = try tiktok(["desc": caption, "poi": cityTag])
        let ig = try instagram(["location": ["name": "Pine Harbor", "category_name": "City"], "caption": ["text": caption]])
        for (url, clip) in [(source, tik), (reel, ig)] {
            let link = try #require(SocialPostLink(url))
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(query == "Cafe Blue Finch, Pine Harbor")
                return [shop]
            }, inspect: { _ in .init(framesDecoded: 2) })
            for final in [false, true] {
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: final)
                #expect(result.findings.cafes.count == 1)
                let suggestion = result.findings.cafes.first
                #expect(suggestion?.taggedMatch == shop && suggestion?.chosen == nil)
            }
        }
        for text in ["Cafe Blue Finch 🫶\nPaid partnership with a sponsor", "🎉 Half Off 🥳",
                     "📱 @CafeBlueFinch 🌞", "🍵 Make This Coffee ✨\n2 cups milk", "🧋 Cafe Blue Finch 🎉 $5"] {
            #expect(SocialCafeTag.cityClue("Pine Harbor", caption: text, evidence: []) == nil, "\(text)")
        }
        #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: []) == nil)
    }

    @Test func aNumberedAddressInOnePhotoDescriptionCanDistinguishTwoBranches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        var album = try tiktok(["imagePost": ["images": Array(repeating: entry, count: 2)],
                                "desc": "Coffee at the pier."], photo: true)
        album.album?.altTexts = ["A sign showing Cafe Blue Finch, 82 Oak Street, Pine Harbor.",
                                 "A window table at Cafe Blue Finch in Pine Harbor."]
        let clip = album
        let good = cityShop
        var other = good
        other.address = "28 Oak St, Pine Harbor"
        other.id = "b"
        let choices = [other, good]
        let reader = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in throw URLError(.timedOut) },
            searchVenue: { _ in choices }, inspect: { _ in Issue.record("Album"); return .init() })
        let link = try #require(SocialPostLink(source))
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.stage == .details && result.findings.incomplete)
        let suggestion = try #require(result.findings.cafes.first)
        #expect(suggestion.tag?.street == "82 Oak Street" && suggestion.taggedMatch == good)
        #expect(suggestion.chosen == nil)
        let frames = ["82", "28"].map { SocialEvidence(kind: .frame, position: 1,
            text: "Cafe Blue Finch, \($0) Oak St, Pine Harbor") }
        #expect(SocialCafeTag.locationClue(nil, caption: "Local cafe.", evidence: frames) == nil)
        for label in ["My house", "Sponsor", "Text me at", "Office of", "Private mailbox for"] {
            let image = SocialEvidence(kind: .frame, position: 1, text: "\(label) Cafe Blue Finch, 82 Oak St, Pine Harbor")
            #expect(SocialCafeTag.locationClue(nil, caption: "Weekend.", evidence: [image]) == nil, "\(label)")
        }
    }

    @Test func backgroundDescriptionsCannotBecomeStopsOrEraseAStorefront() {
        let sign = SocialEvidence(kind: .frame, position: 4, text: "Letterbox Coffee, 24 Rampart Road, Tall Pine.")
        let visit = SocialEvidence(kind: .frame, position: 7, text: "A latte at Letterbox Coffee in Tall Pine.")
        let competitor = SocialEvidence(kind: .frame, position: 2, text: "My table at Maple Loft in Tall Pine.")
        #expect(SocialCafeTag.locationClue(nil, caption: "Coffee outside.", evidence: [competitor])?.name == "Maple Loft")
        for phrase in ["the marina", "a construction site", "the ticket office", "my favorite bench"] {
            let aside = SocialEvidence(kind: .frame, position: 1, text: "Waiting at \(phrase) in Tall Pine.")
            #expect(SocialCafeTag.locationClue(nil, caption: "Coffee outside.", evidence: [aside]) == nil, "\(phrase)")
            for mix in [[aside, sign, visit], [visit, sign, aside]] {
                let result = SocialCafeTag.locationClue(nil, caption: "Coffee outside.", evidence: mix, introductionOnly: true)
                #expect(result?.query == "Letterbox Coffee, 24 Rampart Road, Tall Pine", "\(phrase)")
                #expect(result?.chosen == nil)
            }
        }
        #expect(SocialCafeTag.locationClue(nil, caption: "Coffee outside.", evidence: [sign, competitor]) == nil)
    }

    @Test @MainActor func verifiedTimedCaptionsCanPreviewAnAddressButCannotClaimAVideoRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 290, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "A local cafe!", "poi": cityTag,
                               "video": ["duration": 25, "playAddr": movie, "subtitleInfos": [track]]])
        let correct = cityShop
        for decoded in [0, 8] {
            var requests = [String]()
            var progress = [SocialDeviceReader.Activity]()
            let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
                [.init(kind: .speech, position: 1, text: "Our next latte is at Cafe Blue Finch on Oak Street in Pine Harbour. A great morning.")]
            }, searchVenue: { query in requests.append(query); return [correct] },
               inspect: { _ in .init(framesDecoded: decoded, speechUnavailable: true) })
            let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false) { progress.append($0) }
            #expect(preview.stage == .caption && progress == [.location])
            #expect(preview.findings.cafes.first?.taggedMatch == correct)
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true) { progress.append($0) }
            #expect(checked.stage == (decoded > 0 ? .video : .captionOnly))
            #expect(progress == [.location, .video] && requests == ["Cafe Blue Finch, Pine Harbor"])
            #expect(checked.findings.cafes.first?.chosen == nil)
        }
    }

    @Test func aCityContextNeverSelectsTheWrongTownCategoryOrBranch() throws {
        let sign = SocialEvidence(kind: .frame, position: 1, text: "Cafe Blue Finch")
        var cafe = try #require(SocialCafeTag.cityClue("Pine Harbor", caption: "", evidence: [sign]))
        let correct = cityShop
        var wrongTown = correct
        wrongTown.id = "west"
        wrongTown.address = "12 Pine Harbor St, West Pine Harbor, ME"
        var hotel = correct
        hotel.id = "hotel"
        hotel.coffeeCategory = false
        var other = correct
        other.id = "annex"
        other.name += " Annex"
        cafe.resolve([wrongTown, hotel, other])
        #expect(cafe.taggedMatch == nil && cafe.choices.isEmpty)
        var second = correct
        second.id = "second"
        second.address = "121 Beech Lane, Pine Harbor, ME"
        cafe.resolve([wrongTown, hotel, correct, second, correct])
        #expect(cafe.choices == [correct, second] && cafe.taggedMatch == nil && cafe.chosen == nil)
        #expect(SocialCafeTag.cityClue("Pine Harbor", caption: "Cafe Red Door", evidence: [sign]) == nil)
        for phrase in ["Try this cafe", "Fresh roasted coffee", "Cafe @someone", "Cafe 4.99",
                       "Iced coffee", "NOT COFFEE", "Cafe Blue at info@example.org", "Cafe http://example.org",
                       "A day at Cafe Blue Finch in River City.", "More than a cafe"] {
            #expect(SocialCafeTag.cityClue("Pine Harbor", caption: phrase, evidence: []) == nil)
        }
        #expect(SocialCafeTag.town(["name": "12 Pine St"], type: "City") == nil)
        #expect(SocialCafeTag.town(["name": "Pine Harbor"], type: "Hotel") == nil)
        let twoStops = "At Cafe Blue Finch in Pine Harbor. Then at Cafe Red Door in Pine Harbor."
        #expect(SocialCafeTag.cityClue("Pine Harbor", caption: twoStops, evidence: []) == nil)
    }

    @Test func aCoffeeIngredientOrAnExactMeasureDoesNotMakeARecipeDrinkable() throws {
        let counterexamples = [
            "Mocha muffins\n140 g flour\n20 g cocoa\n60 ml milk\nMix well. Bake for 18 minutes.",
            "Green tea plant food\n1 cup water\n1 tbsp tea leaves\nMix well. Pour onto the soil.",
            "Coffee maker cleaning solution\n2 tsp citric acid\n500 ml water\nMix. Run the descaling cycle.",
            "Peppermint latte wax melts\n20 g soy wax\n1 tsp fragrance oil\nMelt then pour into molds.",
            "Cold brew for dogs\n1 cup water\n20 ml broth\nMix and pour into your dog's bowl."
        ]
        for material in counterexamples {
            let caption = SocialReader.read(source: source, caption: material)
            #expect(caption.recipes.isEmpty, "Unexpected drink for \(material)")
            let album = SocialReader.read(source: source, caption: "My weekend", supplemental: [
                .init(kind: .slide, position: 1, text: material)
            ])
            #expect(album.recipes.isEmpty, "Unexpected slide for \(material)")
        }
        let drinks = ["Cookie Butter Latte", "Strawberry Cake Mocha", "Brownie Cold Brew"]
        for title in drinks {
            let drink = title + "\n2 shots espresso\n150 ml milk\n1 tsp vanilla syrup\nStir and pour over ice."
            let result = SocialReader.read(source: source, caption: drink, supplemental: [
                .init(kind: .speech, position: 0, text: "Rinse the filter before brewing. Serve with a muffin.")
            ])
            #expect(result.recipes.first?.drink.name == title)
        }
        let possible = SocialReader.read(source: source, caption: "A special moment\n2 cups sugar\n1 cup water\nMix well.")
        var queue = SocialTicket(owner: "guest", source: source, findings: possible)
        queue.confirm(.whenReady)
        #expect(queue.readyIDs(automatic: true).isEmpty)
    }

    @Test func aDrinkTitleCannotOverrideTheStatedUseOfTheMixture() {
        let base = "Sage Tea\n2 tsp sage\n200 ml water\nStir together."
        #expect(SocialReader.read(source: source, caption: base).recipes.first?.isCompleteForSocialSave == true)
        for purpose in ["Pour it through your machine to remove stains.",
                        "Run this through the brewer to clean it.",
                        "Apply the solution to a rug and wait ten minutes.",
                        "Stir into the bathtub and soak for a while.",
                        "Spray it onto your upholstery.",
                        "Mix the concentrate into your bath.",
                        "Use it to descale your kettle."] {
            let all = SocialReader.read(source: source, caption: base + "\n" + purpose)
            #expect(all.recipes.isEmpty, "\(purpose)")
            for kind in [SocialEvidence.Kind.speech, .slide, .frame] {
                let media = [SocialEvidence(kind: kind, position: 3, text: purpose)]
                #expect(SocialReader.read(source: source, caption: base, supplemental: media).recipes.isEmpty,
                        "\(purpose)")
            }
        }
        for after in ["Set the jar in an ice bath.", "Serve over ice. Remember to clean the grinder after brewing.",
                      "Brew the tea. Pour through a coffee filter into the glass.", "Enjoy while you take a bath."] {
            let result = SocialReader.read(source: source, caption: base + "\n" + after)
            #expect(result.recipes.count == 1, "\(after)")
        }
    }

    @Test func aLateUnambiguousBatchCanJoinTheSameUntouchedDrinkWithoutRebindingIt() throws {
        let page = try tiktok()
        let drink = RecipePart(name: "Nutmeg Latte", items: [.parse("1 shot espresso"), .parse("15 ml nutmeg syrup")],
                               steps: ["Stir over ice."])
        let early = RecipeImport(source: source, creator: page.credit.handle, drink: drink)
        let first = SocialTicket(owner: "guest", source: source, findings: .init(recipes: [early], credit: page.credit))
        var expanded = early
        let batch = RecipePart(name: "Nutmeg syrup", items: [.parse("75 g sugar"), .parse("75 ml water"), .parse("2 g nutmeg")],
                               steps: ["Simmer for five minutes."])
        expanded.id = UUID()
        expanded.drink.id = UUID()
        expanded.drink.items[1].id = UUID()
        expanded.drink.items[1].componentID = batch.id
        expanded.components = [batch]
        for mutation in ["none", "amount", "method", "tools", "link", "alternatives", "name", "yield"] {
            var updated = expanded
            switch mutation {
            case "amount": updated.drink.items[1].amount = 50
            case "method": updated.drink.steps = ["Blend."]
            case "tools": updated.drink.tools = ["Shaker"]
            case "link": updated.drink.items[1].componentID = nil
            case "alternatives": updated.drink.alternatives = ["Plain syrup"]
            case "name": updated.components[0].name = "Vanilla syrup"
            case "yield": updated.drink.yield = "3 drinks"
            default: break
            }
            let later = SocialFindings(recipes: [updated], credit: page.credit)
            var shown = first
            shown.checkVideo(.init(findings: later, stage: .video), against: first)
            var deferred = first
            deferred.saveWhenReady(continuing: first)
            deferred.finishPost(later)
            for ticket in [shown, deferred] {
                let recipe = try #require(ticket.findings.recipes.first)
                #expect(recipe.id == early.id && recipe.drink.id == drink.id)
                #expect(recipe.drink.items.map(\.id) == drink.items.map(\.id))
                #expect(recipe.drink.items.map(\.amount) == drink.items.map(\.amount))
                #expect(recipe.components.count == (mutation == "none" ? 1 : 0))
                #expect(recipe.drink.items.last?.componentID == (mutation == "none" ? batch.id : nil))
                #expect(ticket.selectedIDs.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
            }
        }
        var edited = first
        edited.findings.recipes[0].drink.items[1].amount = 10
        edited.checkVideo(.init(findings: .init(recipes: [expanded], credit: page.credit), stage: .video), against: first)
        #expect(edited.findings.recipes.first?.components.isEmpty == true)
        #expect(edited.findings.recipes.first?.drink.items.last?.amount == 10)
    }

    @Test func bothTheCafeAndTheDrinkSurviveIndependentEvidenceChannels() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let drink = "Apricot Tea\n6 oz black tea\n20 ml apricot syrup\nStir together."
        let separate: [(SocialPublicPost, String, [SocialEvidence])] = [
            (try tiktok(["desc": drink, "poi": taggedShop]), source, []),
            (try instagram(["caption": ["text": drink], "location": reelTag]), reel, []),
            (try tiktok(["desc": drink]), source, [.init(kind: .speech, position: 6,
                 text: "I got the recipe from Sunstone Coffee in River City.")]),
            (try tiktok(["desc": drink]), source, [.init(kind: .frame, position: 1, text: "📍 Copper Cafe, River City")]),
            (try tiktok(["desc": "📍 Westwind Coffee, River City"]), source,
             [.init(kind: .frame, position: 3, text: drink)])
        ]
        for (page, url, cues) in separate {
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in [] }, inspect: { _ in
                .init(evidence: cues, framesDecoded: 5)
            })
            let found = try await reader.read(#require(SocialPostLink(url)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(found.findings.recipes.first?.drink.name == "Apricot Tea")
            #expect(found.findings.cafes.count == 1, "Missing independent shop in \(page.caption) \(cues)")
            #expect(found.findings.cafes.first?.chosen == nil)
            if let tag = page.taggedCafe {
                #expect(found.findings.cafes.first?.tag == tag.tag)
            }
        }
    }

    @Test func measureLabelsAndMachineCareStayOutOfRecipeReview() {
        for text in [
            "Coffee cleaning routine\n1 cup warm water\n1 tsp baking soda\nShake, discard and rinse the jug.",
            "Nutrition panel for almond milk\n30 mg sodium\n2 g fat\n8 g protein\nCheck the labels.",
            "Espresso sandwich buns 🥯\n150 g flour\n1 shot espresso\nMix, knead, and bake until golden.",
            "Coffee body oil\n1 tbsp coffee\n2 tbsp oil\nShake and apply to your arms.",
            "Tea craft tutorial\n3 bags black tea\n1 cup water\nSteep the tea. Brush on paper and allow to dry.",
            "Matcha bundle\n8 oz tea\n1 whisk\n1 bowl\nOrder now for free shipping."
        ] {
            let result = SocialReader.read(source: source, caption: text)
            #expect(result.recipes.isEmpty, "A product or chore became a drink in \(text)")
        }
        let clean = "Sesame Latte\n1 shot espresso\n120 ml sesame milk\nStir and serve.\nRinse the pitcher after use."
        #expect(SocialReader.read(source: source, caption: clean).recipes.count == 1)
        let tea = "Summer Green Tea\n200 ml water\n2 tsp green tea\nPour over the tea leaves. Steep for 3 minutes."
        #expect(SocialReader.read(source: source, caption: tea).recipes.count == 1)
    }

    @Test func aShopIntroductionCannotBecomeTheDrinkTitleOrHideAnIndependentMethod() throws {
        let material = [
            ("Our morning at Clearwater Coffee in Fair Hill was great. Peach Soda\n20 ml peach juice\n4 oz soda water\nPour over ice.",
             [SocialEvidence](), "Peach Soda"),
            ("My order at Clearwater Coffee in Fair Hill",
             [.init(kind: .frame, position: 0, text: "Peach Tea. Stir 15 ml peach syrup into 1 cup black tea.")], "Peach Tea"),
            ("My order at Clearwater Coffee in Fair Hill",
             [.init(kind: .frame, position: 0, text: "Cherry Coffee. Pour 1 shot espresso over 6 oz cherry juice.")], "Cherry Coffee"),
            ("The barista showed us how she does blackberry matcha.",
             [.init(kind: .speech, position: 5, text: "At Clearwater Coffee in Fair Hill I learned to whisk one teaspoon of matcha into one cup of blackberry milk.")], "blackberry matcha"),
            ("Here's how this shop makes a pear latte.",
             [.init(kind: .speech, position: 5, text: "At Clearwater Coffee in Fair Hill I learned to mix one shot of espresso with two teaspoons of pear syrup.")], "pear latte")
        ]
        for (caption, observations, name) in material {
            let result = SocialReader.read(source: source, caption: caption, supplemental: observations)
            #expect(result.recipes.count == 1 && result.recipes.first?.drink.name.ingredientKey == name.ingredientKey, "\(caption)")
            #expect(result.recipes.first?.drink.items.filter { $0.amount != nil }.count == 2)
            #expect(result.cafes.contains { $0.name == "Clearwater Coffee" && $0.city == "Fair Hill" })
        }
        for intro in ["A discount from", "Sponsored by", "I ordered the beans online from"] {
            let result = SocialReader.read(source: source, caption: intro + " Pine Coffee in Clear Water\nPeach Latte\n2 shots espresso\n4 oz milk\nStir together.")
            #expect(result.cafes.isEmpty)
        }
    }

    @Test func supplementalImagesCanCarryADrinkEvenWithAnUnrelatedStoreIntroduction() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let post = try instagram([
            "caption": ["text": "Our order at Pine Cone Coffee in Fair Hill"],
            "accessibility_caption": "Pear Coffee. Pour 2 shots espresso over 6 oz pear juice."
        ])
        let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in [] }, inspect: { _ in
            .init(evidence: [], framesDecoded: 6)
        })
        let result = try await reader.read(#require(SocialPostLink(reel)), owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.first?.name == "Pine Cone Coffee")
        #expect(result.findings.recipes.first?.drink.name == "Pear Coffee")
        #expect(result.findings.recipes.first?.drink.items.map(\.amount) == [2, 6])
        #expect(result.findings.recipes.first?.isCompleteForSocialSave == false)
    }

    @Test func oneNamedShopWithoutATownStaysLocalEvenWhenTheRecipeIsComplete() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let page = try tiktok(["desc": "Ginger Tea\n1 tsp ginger\n120 ml water\nSteep for three minutes."])
        let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in
            Issue.record("A name without a city must stay on device.")
            return []
        }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 2, text: "I visited Laurel Cove Coffee.")], framesDecoded: 7)
        })
        let link = try #require(SocialPostLink(source))
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let preview = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let full = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        var sheet = preview
        sheet.checkVideo(full, against: preview)
        #expect(sheet.findings.recipes.count == 1)
        let cafe = try #require(sheet.findings.cafes.first)
        #expect(cafe.name == "Laurel Cove Coffee" && cafe.city.isEmpty)
        #expect(!cafe.awaitsLookup && cafe.chosen == nil)
        sheet.confirm(.whenReady)
        #expect(!sheet.readyIDs(automatic: true).contains(cafe.id))
    }

    @Test func thePurposeOfTheInstructionsMattersMoreThanTheDrinkName() {
        let handcrafts = [
            "Vanilla Latte Soap\n80 g shea butter\n20 ml coffee oil\nMix together. Pour into a mold.",
            "Cinnamon Tea\n100 ml distilled water\n3 ml cinnamon essence\nShake firmly.\nNot for consumption.",
            "Espresso Scrub\n30 g ground coffee\n2 tbsp coconut oil\nMix and apply to damp skin."
        ]
        for text in handcrafts {
            #expect(SocialReader.read(source: source, caption: text).recipes.isEmpty)
            #expect(SocialReader.read(source: source, caption: "A weekend project",
                                      supplemental: [.init(kind: .frame, position: 3, text: text)]).recipes.isEmpty)
        }
        let edible = "Cinnamon Tea\n120 ml hot tea\n20 ml oat milk\nMix until frothy."
        #expect(SocialReader.read(source: source, caption: edible).recipes.count == 1)
        let scene = SocialReader.read(source: source, caption: edible, supplemental: [
            .init(kind: .speech, position: 2, text: "Light a candle while your drink cools.")
        ])
        #expect(scene.recipes.first?.drink.name == "Cinnamon Tea")
    }

    @MainActor
    @Test func aMissingCoverCannotPassForABlankOrCheckedImage() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let caption = "Recipe: Pine Nut Latte\n120 ml milk\n30 ml espresso\n1 tsp honey\nStir until smooth."
        let posts = [
            (try tiktok(["desc": caption]), source, image),
            (try instagram(["caption": ["text": caption]]), reel, "https://scontent.cdninstagram.com/preview.jpg")
        ]
        enum Cover { case absent, unreadable, blank, correction }
        for (base, url, address) in posts {
            let link = try #require(SocialPostLink(url))
            for channel in [Cover.absent, .unreadable, .blank, .correction] {
                var item = base
                if channel != .absent { item.cover = URL(string: address) }
                let post = item
                let reader = SocialDeviceReader(load: { _ in post }, cover: { _ in
                    switch channel {
                    case .absent: Issue.record("Requested a missing cover"); return nil
                    case .unreadable: return nil
                    case .blank: return ""
                    case .correction: return "Correction: use 2 tsp honey instead of 1 tsp."
                    }
                }, inspect: { _ in .init(framesDecoded: 4) })
                let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                try #require(early.stage == .caption && early.findings.recipes.count == 1)
                let first = SocialTicket(owner: "guest", source: url, findings: early.findings)
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let draft = try #require(final.findings.recipes.first)
                #expect(draft.drink.items.compactMap(\.amount) == [120, 30, 1])
                var live = first
                live.checkVideo(final, against: first)
                var queued = first
                queued.saveWhenReady(continuing: first)
                queued.minimize()
                try #require(queued.valid && queued.media == .preview)
                queued.finishPost(final.findings, rejected: final.rejected)
                queued.minimize()
                #expect(queued.valid && queued.findings.recipes.count == 1)
                if channel == .unreadable {
                    #expect(final.stage == .partial && final.findings.incomplete)
                    #expect(live.findings.incomplete && live.draftForConfirmation == nil)
                    #expect(queued.findings.incomplete && queued.readyIDs(automatic: true).isEmpty)
                } else if channel == .correction {
                    #expect(draft.warnings.contains { $0.contains("2 tsp") })
                    #expect(queued.readyIDs(automatic: true).isEmpty)
                } else {
                    #expect(final.stage == .video && !final.findings.incomplete)
                    #expect(!live.findings.incomplete && !queued.findings.incomplete)
                }
            }
        }
    }

    @MainActor
    @Test func aWithdrawnTagCannotOverwriteAnIndependentCafeFromTheMovie() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let posts = [
            (try tiktok(["desc": "Our morning walk", "poi": taggedShop]), source),
            (try instagram(["caption": ["text": "Our morning walk"], "location": reelTag]), reel)
        ]
        for (post, url) in posts {
            let link = try #require(SocialPostLink(url))
            let tagged = try #require(post.taggedCafe)
            let notice = SocialReader.Rejections(objects: [tagged.name.placeWords])
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 6, text: "📍 Meadow Cliff Cafe | Harbor | Bayhaven")],
                      framesDecoded: 3, notices: notice)
            })
            let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            try #require(early.stage == .caption && early.findings.cafes.first?.name == tagged.name)
            let late = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(late.findings.cafes.map(\.name) == ["Meadow Cliff Cafe"])
            let first = SocialTicket(owner: "guest", source: url, findings: early.findings)
            var live = first
            live.checkVideo(late, against: first)
            #expect(live.findings.cafes.map(\.name) == ["Meadow Cliff Cafe"])
            var saved = first
            saved.saveWhenReady(continuing: first)
            saved.finishPost(late.findings, rejected: late.rejected)
            #expect(saved.findings.cafes.map(\.name) == ["Meadow Cliff Cafe"])
            #expect(saved.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor
    @Test func anExplicitWithdrawalCanReferToTheOneTaggedBusinessAlone() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let caption = "A morning coffee on our walk."
        let posts = [
            (try tiktok(["desc": caption, "poi": taggedShop]), source),
            (try instagram(["caption": ["text": caption], "location": reelTag]), reel)
        ]
        for (post, url) in posts {
            let link = try #require(SocialPostLink(url))
            let tagged = try #require(post.taggedCafe)
            for (line, withdraw) in [("Update: we never went to this coffee shop.", true),
                                     ("Ignore this cafe's old hours.", false)] {
                for kind in [SocialEvidence.Kind.speech, .frame] {
                    let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                        .init(evidence: [.init(kind: kind, position: 9, text: line)], framesDecoded: 3)
                    })
                    let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                    try #require(early.stage == .caption && early.findings.cafes.first?.name == tagged.name)
                    let first = SocialTicket(owner: "guest", source: url, findings: early.findings)
                    let late = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                    #expect(late.findings.cafes.isEmpty == withdraw)
                    #expect(late.rejected.excludes(tagged.name) == withdraw)
                    #expect(!late.rejected.excludes("Different Shop"))
                    var shown = first
                    shown.checkVideo(late, against: first)
                    #expect(shown.findings.cafes.isEmpty == withdraw)
                    var saved = first
                    saved.saveWhenReady(continuing: first)
                    saved.minimize()
                    saved.finishPost(late.findings, rejected: late.rejected)
                    #expect(saved.valid && saved.findings.cafes.isEmpty == withdraw)
                }
            }
        }
    }

    @MainActor
    @Test func aLateWholeCafeWithdrawalClearsOnlyTheUntouchedPreview() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Silver Chime Coffee", town = "Kiteborough"
        let page = try tiktok(["desc": "We visited \(name) in \(town)."])
        let link = try #require(SocialPostLink(source))
        let listing = SocialMapPlace(id: "first", name: name, address: "46 Winter Avenue, \(town)",
                                     latitude: 5, longitude: 8, coffeeCategory: true, locality: town)
        let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in [listing] }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 3, text: "Correction: disregard the cafe recommendation.")],
                  framesDecoded: 1)
        })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let preview = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let provisional = try #require(preview.findings.cafes.first)
        #expect(provisional.taggedMatch == listing)
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(final.findings.cafes.isEmpty && final.rejected.excludes(name))
        #expect(!final.rejected.excludes("Another Forest Cafe"))
        var automatic = preview
        automatic.checkVideo(final, against: preview)
        #expect(automatic.findings.cafes.isEmpty)
        var edited = preview
        edited.findings.cafes[0].choose(listing)
        edited.checkVideo(final, against: preview)
        #expect(edited.findings.cafes.first?.chosen == listing)
    }

    @MainActor
    @Test func aLateWithdrawalCanOnlyRemoveTheUneditedSuggestionForThisShare() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let cases = [
            (try tiktok(["desc": "Swan Latte\n120 ml milk\n30 ml espresso\n1 tsp sugar\nStir until smooth."]),
             "Please do not use this recipe.", true),
            (try tiktok(), "Please do not use this recipe.", true),
            (try tiktok(["desc": "We visited Linden Walk Coffee in Langford, XP."]),
             "Correction: we never visited that cafe.", false)
        ]
        let shop = SocialMapPlace(id: "local", name: "Linden Walk Coffee", address: "33 Willow Rd, Langford, XP 94518",
                                  latitude: 4, longitude: 8, coffeeCategory: true, locality: "Langford")
        for (post, notice, recipe) in cases {
            for kind in [SocialEvidence.Kind.speech, .frame] {
                let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in [shop] }, inspect: { _ in
                    .init(evidence: [.init(kind: kind, position: 7, text: notice)], framesDecoded: 5)
                })
                let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let first = SocialTicket(owner: "guest", source: source, findings: preview.findings)
                try #require(preview.stage == .caption && !first.findings.isEmpty && first.canContinueReading(first))
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(final.findings.isEmpty && final.rejected.recipes == recipe)
                var shown = first
                shown.checkVideo(final, against: first)
                #expect(shown.findings.isEmpty && shown.selectedIDs.isEmpty && shown.draftForConfirmation == nil)
                var queued = first
                queued.saveWhenReady(continuing: first)
                queued.minimize()
                try #require(queued.valid && queued.readOnDevice == true)
                var resumed = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(queued))
                resumed.finishPost(final.findings, rejected: final.rejected)
                resumed.finishPost(final.findings, rejected: final.rejected)
                #expect(resumed.action == .linkOnly && resumed.valid && resumed.findings.credit == first.findings.credit)
                #expect(resumed.readyIDs(automatic: true).isEmpty && resumed.findings.isEmpty)
                var edited = first
                if recipe {
                    let original = try #require(edited.findings.recipes.first)
                    edited.findings.recipes[0].drink.name = "My evening drink"
                    edited.reviewed.insert(original.id)
                    edited.checkVideo(final, against: first)
                    let retained = try #require(edited.findings.recipes.first)
                    #expect(retained.id == original.id && retained.drink.name == "My evening drink")
                    #expect(retained.warnings.count > original.warnings.count && edited.selectedIDs.isEmpty)
                    #expect(edited.draftForConfirmation == nil && edited.captionForConfirmation == nil)
                } else {
                    try #require(edited.findings.cafes.first?.choices.contains(shop) == true)
                    edited.findings.cafes[0].choose(shop)
                    edited.checkVideo(final, against: first)
                    #expect(edited.findings.cafes.first?.chosen == shop && edited.findings.cafes.first?.confirmedManually == true)
                }
                var unrelated = SocialTicket(owner: "other", source: source, findings: preview.findings)
                let copy = unrelated
                unrelated.checkVideo(final, against: first)
                #expect(unrelated == copy)
            }
        }
    }

    @Test func laterMediaCanWithdrawANonDrinkOrImaginaryShopWithoutReplacingAnEdit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let cases = [
            (try tiktok(), "External use only. Apply to clean skin."),
            (try tiktok(["desc": placeCaption, "poi": taggedShop]), "These are fictional cafes in a story.")
        ]
        for (post, notice) in cases {
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 13, text: notice)], framesDecoded: 8)
            })
            let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            let first = SocialTicket(owner: "guest", source: source, findings: early.findings)
            try #require(early.stage == .caption && !first.findings.isEmpty)
            let late = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(late.findings.isEmpty)
            var sheet = first
            sheet.checkVideo(late, against: first)
            #expect(sheet.findings.isEmpty)
            #expect(sheet.selectedIDs.isEmpty)
            if !first.findings.recipes.isEmpty {
                var edited = first
                edited.findings.recipes[0].drink.name = "My own drink"
                edited.checkVideo(late, against: first)
                #expect(edited.findings.recipes.first?.drink.name == "My own drink")
                #expect(edited.selectedIDs.isEmpty)
            }
        }
    }

    @Test func aFictionalMapInAStoryCannotBecomeARealPlace() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let post = try tiktok(["desc": "A tour of imaginary coffee shops in my novel.", "poi": cityTag])
        let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in
            Issue.record("A fictional stop must never trigger a search.")
            return []
        }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 3, text: "Cafe: Fable House | Pine Harbor"),
                             .init(kind: .speech, position: 3, text: "This fictional coffee shop overlooks the river.")],
                  framesDecoded: 7)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.isEmpty)
    }

    @Test func aFailedFilmStillUsesTheWholePublisherTrackAfterLeavingTheSheet() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        var page = try tiktok(["desc": "Four cafes in one morning", "poi": cityTag])
        page.subtitles = URL(string: movie)
        let post = page
        let names = ["Red Bird", "Silver Beach", "Cotton House", "Meadow Coffee"]
        let listings = names.enumerated().map { index, name in
            SocialMapPlace(id: "c\(index)", name: name, address: "\(11 + index) Crown Lane, Pine Harbor, VT",
                           latitude: 44, longitude: -72, coffeeCategory: true)
        }
        for leaveEarly in [true, false] {
            let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in
                names.enumerated().map { i, stop in
                    SocialEvidence(kind: .speech, position: i * 7, text: "Our next stop is " + stop + ".")
                }
            }, searchVenue: { _ in listings }, inspect: { _ in throw RecipeImportError.unavailable })
            if !leaveEarly {
                let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                #expect(early.stage == .caption)
            }
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.stage == .details && result.findings.incomplete)
            #expect(result.findings.cafes.map(\.name) == names)
            #expect(result.findings.cafes.allSatisfy { $0.chosen == nil && $0.choices.count == 1 })
        }
    }

    @Test func aMeasuredDrinkAndASeparateExplicitVenueBothSurviveAStory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let shop = "📍 Linden Roasters | Forest Hill | River City"
        let portion = "Amber Latte\n140 ml whole milk\n20 ml amber syrup\nStir over ice."
        for (title, picture) in [(shop, portion), (portion, shop)] {
            let fixture = try instagram(["caption": ["text": title]])
            let reader = SocialDeviceReader(load: { _ in fixture }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 2, text: picture)], framesDecoded: 14)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.map(\.name) == ["Linden Roasters"])
            #expect(result.findings.recipes.map(\.drink.name) == ["Amber Latte"])
            #expect(result.findings.recipes.first?.drink.items.map(\.name) == ["whole milk", "amber syrup"])
            #expect(result.findings.recipes.first?.drink.steps == ["Stir over ice."])
        }
    }

    @Test func noLocalSpeechEngineIsNeededForAQuotedTourWithVerifiableBusinessNames() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 420, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "These are our stops for espresso.", "poi": cityTag,
                               "video": ["duration": 58, "playAddr": movie, "subtitleInfos": [track]]])
        let names = ["The Prairie Hotel", "Copper Kite", "Granite Street Coffee"]
        let listings = names.enumerated().map { i, name in
            SocialMapPlace(id: "v\(i)", name: name, address: "\(i+4) Elm St, Pine Harbor, CT",
                           latitude: 44, longitude: -70, coffeeCategory: i != 0)
        }
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in [
            .init(kind: .speech, position: 6, text: "a few blocks away The Prairie Hotel has a coffee bar"),
            .init(kind: .speech, position: 27, text: "my favorite is Copper Kite"),
            .init(kind: .speech, position: 34, text: "Our next stop is Granite Street Coffee."),
            .init(kind: .speech, position: 50, text: "Thanks to our sponsor Harbor Tours!")
        ] }, searchVenue: { _ in listings }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 34, text: "Granite Street Coffee")],
                  framesDecoded: 20, speechUnavailable: true)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.map(\.name) == names)
        #expect(result.findings.cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
    }

    @Test @MainActor func earlyTourStopsStayReviewableAndFinishInVideoOrderWithoutDuplicateLookups() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 420, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "Three cafes around town.", "poi": cityTag,
                               "video": ["duration": 90, "playAddr": movie, "subtitleInfos": [track]]])
        let names = ["Juniper Coffee", "Cloud Nine", "Beryl Corner"]
        var searches = [String]()
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in [
            .init(kind: .speech, position: 19, text: "My favorite is Cloud Nine."),
            .init(kind: .speech, position: 45, text: "Our last stop is Beryl Corner.")
        ] }, searchVenue: { query in
            searches.append(query)
            guard let name = names.first(where: { query == $0 + ", Pine Harbor" }) else { return [] }
            return [.init(id: name, name: name, address: "17 Palm Way, Pine Harbor, ME",
                          latitude: 44, longitude: -70, coffeeCategory: true)]
        }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 2, text: "Juniper Coffee")],
                  framesDecoded: 70, speechUnavailable: true)
        })
        let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(preview.stage == .caption && preview.findings.cafes.map(\.name) == Array(names.dropFirst()))
        guard preview.stage == .caption else { return }
        let first = SocialTicket(owner: "guest", source: source, findings: preview.findings)
        var leave = first
        leave.saveWhenReady(continuing: first)
        #expect(leave.media == .preview && leave.readyIDs(automatic: true).isEmpty)
        let complete = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        var live = first
        live.checkVideo(complete, against: first)
        #expect(live.findings.cafes.map(\.name) == names)
        #expect(Set(live.findings.cafes.map(\.id)).isSuperset(of: first.findings.cafes.map(\.id)))
        #expect(live.findings.cafes.allSatisfy { $0.chosen == nil })
        #expect(searches.count == names.count && Set(searches).count == searches.count)
    }

    @Test func aLogoOrMenuItemBelowANameIsNotABranch() {
        let sign = "Honey Tree"
        let noise = [SocialEvidence(kind: .frame, position: 17, text: sign + "\nEXTRAS")]
        #expect(SocialPostReader.Post.sign(for: sign, in: noise) == nil)
        let street = SocialEvidence(kind: .frame, position: 24, text: sign + "\nGrove Avenue")
        #expect(SocialPostReader.Post.sign(for: sign, in: noise + [street]) == "0:24 · Honey Tree / Grove Avenue")
    }

    @Test @MainActor func theAuthorAndTimedTrackCanPreviewAMixedVenueWithoutSelectingIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 290, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "Quiet Room has a bakery, espresso and bagels.", "poi": cityTag,
                               "video": ["duration": 65, "playAddr": movie, "subtitleInfos": [track]]])
        let listing = SocialMapPlace(id: "Q", name: "Quiet Room", address: "10 Beech Street, Pine Harbor, CT",
                                     latitude: 44, longitude: -70, coffeeCategory: false)
        var queries = [String]()
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
            [.init(kind: .speech, position: 5, text: "Quiet Room is a bakery and cafe in Pine Harbor.")]
        }, searchVenue: { query in queries.append(query); return [listing] }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 4, text: "Quiet Room")], framesDecoded: 8)
        })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(first.stage == .caption)
        guard first.stage == .caption else { return }
        let movie = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(movie.stage == .video && movie.findings.cafes.count == 1)
        #expect(queries == ["Quiet Room, Pine Harbor"])
        for output in [first, movie] {
            #expect(output.findings.cafes.first?.choices == [listing])
            #expect(output.findings.cafes.first?.chosen == nil && output.findings.cafes.first?.tag == nil)
        }
    }

    @Test func aTitleShownAgainAtTheSpokenIntroductionRetainsItsTimestamp() throws {
        var movie = SocialMovieReader.Result()
        var seen = Set<String>()
        for moment in [0, 26] {
            _ = try SocialMovieReader.recognizeFrame(at: moment, publicPost: true, seen: &seen, result: &movie) {
                "Cafe Blue Finch"
            }
        }
        let input = SocialPostEvidence(caption: "", media: movie.evidence, cues: [])
        #expect(input.frames.map(\.position) == [0, 26])
        #expect(input.blocks.count == 1)
        #expect(seen.isEmpty)
        #expect(!movie.incomplete)
        _ = try SocialMovieReader.recognizeFrame(at: 27, publicPost: true, seen: &seen, result: &movie) {
            throw RecipeImportError.unreadable
        }
        #expect(!movie.incomplete)
        _ = try SocialMovieReader.recognizeFrame(at: 28, publicPost: true, seen: &seen, result: &movie) {
            throw RecipeImportError.unavailable
        }
        #expect(movie.incomplete)
        #expect(throws: CancellationError.self) {
            _ = try SocialMovieReader.recognizeFrame(at: 29, publicPost: true, seen: &seen, result: &movie) {
                throw CancellationError()
            }
        }
    }

    @Test func allPublicClipsSampleTitlesAndEndingsWithABoundedLongFormBudget() throws {
        for duration in [0.25, 12, 23.8, 24.01, 45.4, 90, 120, 125, 245.3, 600] {
            let frames = try SocialMovieReader.postTimes(for: duration)
            #expect(frames.count <= 182 && frames.first == 0)
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0 < $1 })
            if duration > 24 {
                #expect(Array(frames.prefix(7)) == [0, 0.5, 1.5, 2.5, 3.5, 4.5, 5.5])
                #expect(abs((frames.last ?? 0) - (duration - 0.25)) < 0.001)
                #expect(try #require(frames.last) - frames[frames.count - 2] <= 1.5)
                if duration >= 120 { #expect(frames.count >= 60) }
            }
        }
        for duration: Double in [0, -1, .nan, .infinity, 601] {
            #expect(throws: RecipeImportError.self) { try SocialMovieReader.postTimes(for: duration) }
        }
        #expect(throws: RecipeImportError.self) { try SocialMovieReader.sampleTimes(for: 121) }
    }

    @Test func slightlyLongerMoviesDoNotLoseTheirRegularSamples() throws {
        var previous = 0
        for end in stride(from: 0.25, through: 600.0, by: 0.25) {
            let plan = try SocialMovieReader.postTimes(for: end)
            if plan.count < previous {
                Issue.record("Lost \(previous - plan.count) samples at \(end)s.")
            }
            previous = plan.count
        }
    }

    @Test func oneSecondCardsStayInRangeThroughThreeMinutesEvenWithoutThumbnailHints() throws {
        // Test every possible title position, including cuts that aren't
        // different enough from their neighbors for a contrast trigger.
        for duration in [46.25, 68.8, 92, 123.4, 145, 179.1, 180, 360, 600] {
            let times = try SocialMovieReader.postTimes(for: duration)
            let maximum = zip(times, times.dropFirst()).map { $1 - $0 }.max() ?? 0
            #expect(maximum <= (duration <= 180 ? 1.001 : 3.5))
            let grid = (0..<(2 * times.count - 1)).map { i in
                (i, Array(repeating: i.isMultiple(of: 2) ? 0 : 900, count: 60))
            }
            let full = SocialMovieReader.selectingDetails(times, contrast: Dictionary(uniqueKeysWithValues: grid))
            #expect(Set(times).isSubset(of: Set(full)))
            #expect(full.count <= 192)
        }
    }

    @Test func independentCaptionAndNarrationKeepTheirOwnMeasuredLists() {
        let cocoa = "Orchid Cocoa\n2 tsp cocoa powder\n1 cup milk\nWhisk until smooth."
        let tea = "Amber Iced Tea\n175 ml green tea\n1 tsp honey\n35 ml peach nectar\n15 ml lime juice\nShake over ice and serve."
        let steps = ["Start with 175 ml green tea.", "Add 1 tsp honey and 35 ml peach nectar.",
                     "Pour in 15 ml lime juice.", "Shake over ice and serve."]
        for channel in [SocialEvidence.Channel.spoken, .timed] {
            for intro in ["Amber Iced Tea", "Make Amber Iced Tea with me.", "Today we are making an Amber Iced Tea."] {
                let blocks = ([intro] + steps).enumerated().map {
                    SocialEvidence(kind: .speech, position: $0.offset * 4, text: $0.element, channel: channel)
                }
                let result = SocialReader.read(source: source, caption: cocoa, supplemental: blocks)
                #expect(result.recipes.map { $0.drink.name } == ["Orchid Cocoa", "Amber Iced Tea"])
                guard result.recipes.count == 2 else { continue }
                #expect(result.recipes[0].drink.items.map(\.name) == ["cocoa powder", "milk"])
                let second = result.recipes[1]
                #expect(second.drink.items.map(\.name) == ["green tea", "honey", "peach nectar", "lime juice"])
                #expect(second.drink.items.map(\.quantity) == ["175 ml", "1 tsp", "35 ml", "15 ml"])
                #expect(second.drink.steps == steps)
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                ticket.confirm(.whenReady)
                #expect(!ticket.readyIDs(automatic: true).contains(second.id))
            }
            let reversed = ["This is my Orchid Cocoa.", "Start with 1 cup milk.", "Add 2 tsp cocoa powder.", "Whisk until smooth."]
            let media = reversed.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 4, text: $0.element, channel: channel)
            }
            let result = SocialReader.read(source: source, caption: tea, supplemental: media)
            #expect(result.recipes.map { $0.drink.name } == ["Amber Iced Tea", "Orchid Cocoa"])
            #expect(result.recipes.last?.drink.items.map(\.quantity) == ["1 cup", "2 tsp"])
        }
    }

    @Test func correctionsAndProductSubtitlesCannotStartAnotherServing() {
        let caption = "Orchid Cocoa\n2 tsp cocoa powder\n1 cup milk\nWhisk until smooth."
        let measured = ["This is my Amber Iced Tea.", "Start with 175 ml green tea.", "Add 1 tsp honey.", "Shake over ice."]
        for lines in [
            measured + ["Correction: use 3 tsp cocoa powder in the first recipe."],
            measured + ["For the next drink.", "Add 70 ml coffee."],
            ["Amber Iced Tea", "1 x 90 ml travel size, 2 x 120 ml family size.", "Shop on our page."],
            ["This is my Amber Iced Tea.", "Start with 1 cup milk.", "Add 2 tsp cocoa powder.", "Whisk until smooth."]
        ] {
            let media = lines.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 3, text: $0.element, channel: .timed)
            }
            let result = SocialReader.read(source: source, caption: caption, supplemental: media)
            #expect(result.recipes.map { $0.drink.name } == ["Orchid Cocoa"])
            #expect(result.recipes.first?.drink.items.map(\.quantity) == ["2 tsp", "1 cup"])
            if lines.first == measured.first { #expect(result.recipes.first?.isCompleteForSocialSave == false) }
        }
    }

    @Test func spokenPreamblesAndRunOnStepsStaySeparateFromMeasuredIngredients() throws {
        func heard(_ lines: [String], _ caption: String = "", frames: [SocialEvidence] = []) -> SocialFindings {
            let audio = lines.enumerated().map { SocialEvidence(kind: .speech, position: 2 * $0.offset, text: $0.element) }
            let evidence = SocialPostEvidence(caption: caption, media: frames + audio, cues: [])
            return SocialReader.read(source: source, caption: caption, supplemental: evidence.blocks)
        }
        let spoken = heard(["Here's my morning coffee.", "This is my cinnamon latte.",
                            "Mix two shots of espresso, 10 ml of syrup and 100 ml of milk.", "Steam the milk.", "Stir well."])
        #expect(spoken.recipes.count == 1)
        #expect(spoken.recipes.first?.drink.name.lowercased() == "cinnamon latte")
        #expect(spoken.recipes.first?.drink.items.map(\.amount) == [2, 10, 100])
        #expect(spoken.recipes.first?.isCompleteForSocialSave == false)
        let runOn = heard(["Mix together two tablespoons of sugar and one cup of water, bring to a simmer, cool before using."],
                          "Simple Syrup")
        #expect(runOn.recipes.first?.drink.items.map(\.amount) == [2, 1])
        #expect(runOn.recipes.first?.drink.steps.count == 3)
        let pictured = SocialEvidence(kind: .frame, position: 1, text: "Ginger Tea\n20 g ginger\n300 ml hot water")
        let action = heard(["Four minutes later, strain the tea, pour it over ice."], frames: [pictured])
        #expect(action.recipes.first?.drink.steps.map { $0.lowercased() } == ["strain the tea", "pour it over ice."])
        let separate = heard(["This is my mocha.", "Stir in 5 g cocoa.", "This is my orange tea.",
                              "Add 50 ml orange juice.", "Stir to finish."])
        #expect(!separate.recipes.contains { $0.drink.items.count >= 2 })
    }

    @Test @MainActor func aTwoLinePrintedShopAndTownCanSurviveAnEmptyDirectoryInReview() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = RecipeInbox(root: dir.appendingPathComponent("input"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        for (text, expected) in [("Birch Bend Coffee\nGlen Valley", ["Birch Bend Coffee, Glen Valley"]),
                                 ("Birch Bend Coffee\nWinter Menu", []),
                                 // Hours can corroborate a name but never a locality.
                                 ("Birch Bend Coffee\nOpen Daily", ["Birch Bend Coffee"]),
                                 ("Birch Bend Coffee\n$12.00", []),
                                 ("Our House\nGlen Valley", [])] {
            let item = try tiktok(["desc": "Travel weekend"])
            let reader = SocialDeviceReader(load: { _ in item }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 0, text: text)], framesDecoded: 1)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let cafes = result.findings.cafes
            #expect(cafes.map(\.query) == expected, "\(text)")
            #expect(cafes.allSatisfy { $0.requiresLocationConfirmation == true && $0.selectedID == nil })
        }
    }

    @Test func briefDistinctCardsCanBeReadWithoutDiscardingTheOpeningOrClosing() throws {
        for length in [42.0, 76.0, 240.0, 600.0] {
            let times = try SocialMovieReader.postTimes(for: length)
            let i = times.count / 2
            let middle = (times[i] + times[i + 1]) / 2
            let blank = Array(repeating: 0, count: 60)
            let lettered = (0..<60).map { (20...25).contains($0) ? 1280 : 1 }
            let scores = [2 * i: blank, 2 * i + 1: lettered, 2 * i + 2: blank]
            let revised = SocialMovieReader.selectingDetails(times, contrast: scores)
            #expect(revised.contains(middle))
            #expect(revised.prefix(7) == times.prefix(7))
            #expect(revised.suffix(3) == times.suffix(3))
            #expect(revised.count <= 192 && revised.count >= times.count)
            #expect(zip(revised, revised.dropFirst()).allSatisfy { $0 < $1 })
            #expect(SocialMovieReader.selectingDetails(times, contrast: [2 * i + 1: lettered]) == times)
            #expect(SocialMovieReader.selectingDetails(times, contrast: scores.mapValues { _ in lettered }) == times)
            let otherTitle = (0..<60).map { (12...18).contains($0) ? 1750 : 5 }
            let transition = [2 * i: otherTitle, 2 * i + 1: lettered, 2 * i + 2: blank]
            #expect(SocialMovieReader.selectingDetails(times, contrast: transition).contains(middle))
        }
    }

    @Test func opinionsAreNeverPlaceNamesAndSentenceCaptionsStopAtTheNeighborhood() throws {
        let speech = SocialEvidence(kind: .speech, position: 0, text: descriptionOnly)
        let noTag = SocialReader.read(source: source, caption: "#coffeetime", supplemental: [speech])
        #expect(noTag.cafes.isEmpty)
        let written = SocialReader.read(source: source, caption: "Orchard Cafe in Forest Hill is also a guesthouse #dayout",
                                        supplemental: [speech])
        #expect(written.cafes.map(\.query) == ["Orchard Cafe, Forest Hill"])
        #expect(SocialReader.read(source: source, caption: "More than a cafe, it felt like a gallery.").cafes.isEmpty)
    }

    @Test @MainActor func theTaggedBusinessSurvivesAnUnspokenNameAndAMisspelledCaption() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": placeCaption, "poi": taggedShop])
        let speech = SocialEvidence(kind: .speech, position: 0, text: descriptionOnly)
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [speech], framesDecoded: 1)
        })
        let link = try #require(SocialPostLink(source))
        let initial = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(initial.stage == .caption)
        #expect(initial.findings.cafes.map(\.name) == ["Studio Orchard Cafe"])
        let full = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(full.stage == .video)
        #expect(full.findings.cafes.map(\.name) == ["Studio Orchard Cafe"])
        #expect(!full.findings.incomplete && full.findings.recipes.isEmpty)
        var cafe = try #require(full.findings.cafes.first)
        #expect(cafe.city == "River City" && cafe.area == "Forest Hill")
        #expect(cafe.query.contains("Birch Lane 27"))
        #expect(!cafe.query.contains("48800") && !cafe.query.contains("#"))
        let good = SocialMapPlace(id: "right", name: "Cafe Orchard",
                                  address: "Birch Lane 27, Forest Hill, 44200 North Ward, RC",
                                  latitude: 42, longitude: -71, coffeeCategory: false)
        var other = good
        other.id = "other"
        other.address = "Birch Lane 270, Forest Hill, North Ward, RC"
        var queries: [String] = []
        let matches = try await SocialMapLookup.matches(for: cafe) { query in
            queries.append(query)
            return query.hasPrefix("Cafe Orchard,") ? [other, good] : []
        }
        #expect(queries.count <= 2 && queries.contains { $0.hasPrefix("Cafe Orchard,") })
        cafe.resolve(matches)
        #expect(cafe.choices == [good])
        #expect(cafe.chosen == nil)

        var offer = SocialTicket(owner: "guest", source: source, findings: initial.findings)
        let first = offer
        offer.findings.cafes[0].resolve(matches)
        offer.checkVideo(full, against: first)
        #expect(offer.taggedPlaceToConfirm == good && offer.selectedIDs.isEmpty)
        #expect(offer.reviewHeading == "Studio Orchard Cafe")
        #expect(offer.findings.cafes.first?.distinctTaggedName == offer.reviewHeading)
        #expect(offer.taggedPlaceToConfirm?.name == "Cafe Orchard")
        offer.confirm(.whenReady)
        #expect(offer.readyIDs(automatic: true).isEmpty)
        let stored = try inbox.submitSocial(offer)
        var again = try #require(try inbox.sharedPost(owner: "guest", link: link))
        #expect(again == stored)
        let data = String(decoding: try JSONEncoder().encode(again), as: UTF8.self)
        for omitted in ["45559001", "48800", "#daily", "guesthouse", "prettiest"] {
            #expect(!data.contains(omitted))
        }
        again.confirmTaggedPlace(other)
        #expect(again.readyIDs(automatic: true).isEmpty)
        again.confirmTaggedPlace(good)
        #expect(again.findings.cafes.first?.confirmedManually == true)
        #expect(again.findings.cafes.first?.distinctTaggedName == nil)
        #expect(again.findings.cafes.first?.chosen?.name == good.name)
        #expect(again.readyIDs(automatic: false) == [cafe.id])
        let confirmed = try inbox.replaceSocial(again)
        #expect(confirmed.action == .selection && confirmed.valid)
        #expect(throws: RecipeImportError.self) { try inbox.replaceSocial(again) }
    }

    @Test func onlyTheVenueOfTheRequestedPublicPostCanSupplyAName() throws {
        for (key, badValue) in [("ttTypeNameTiny", "Park"), ("ttTypeNameTiny", "Hotel"),
                                ("name", "https://other.example/a"), ("name", "River City"),
                                ("city", "Ask @someone"), ("city", ""), ("name", "Hello\nCafe")] {
            var invalid = taggedShop
            invalid[key] = badValue
            #expect(try tiktok(["poi": invalid]).taggedCafe == nil)
        }
        #expect(try tiktok(["creatorLocation": taggedShop, "location": taggedShop]).taggedCafe == nil)
        #expect(throws: RecipeImportError.self) { try tiktok(["poi": taggedShop, "id": "999"]) }
        #expect(throws: RecipeImportError.self) { try tiktok(["poi": taggedShop, "privateItem": true]) }
        let tag = try #require(try tiktok(["poi": taggedShop, "desc": "#cafeother #food"]).taggedCafe)
        #expect(tag.tag?.alternateName == nil)
        var corrupted = taggedShop
        corrupted["address"] = "Birch Lane 27, https://other.example"
        let limited = try #require(try tiktok(["poi": corrupted, "desc": placeCaption]).taggedCafe)
        #expect(limited.query == "Studio Orchard Cafe, River City" && limited.tag?.alternateName == nil)
    }

    @Test func aSharedBuildingWrongTownOrDifferentStreetCannotConfirmACafe() throws {
        var cafe = try #require(try tiktok(["poi": taggedShop, "desc": placeCaption]).taggedCafe)
        var listing = SocialMapPlace(id: "a", name: "Cafe Orchard", address: "Birch Lane 27, River City",
                                     latitude: 42, longitude: -71, coffeeCategory: false)
        for street in ["Birch Lane 27, Distant Town", "Birch Lane 270, River City", "West Birch Lane 27, River City",
                       "Main Lane 27, River City", "North Ward, Birch Lane 27, River City"] {
            var wrong = listing
            wrong.address = street
            cafe.resolve([wrong])
            #expect(cafe.choices.isEmpty, "Unexpected street match for \(street)")
        }
        var other = listing
        other.name = "Orchard Hotel"
        cafe.resolve([other])
        #expect(cafe.choices.isEmpty)
        var second = listing
        second.id = "b"
        cafe.resolve([listing, second])
        #expect(cafe.taggedMatch == nil && cafe.chosen == nil)
        listing.name = "Studio Orchard Cafe"
        listing.coffeeCategory = true
        cafe.resolve([listing])
        #expect(cafe.taggedMatch == listing && cafe.chosen == nil)
        #expect(cafe.distinctTaggedName == nil)
    }

    @Test func tagsCannotReplaceARecipeAnotherCafeOrARoundup() throws {
        let cafe = try #require(try tiktok(["poi": taggedShop]).taggedCafe)
        var recipe = SocialReader.read(source: source, caption: text)
        #expect(!recipe.recipes.isEmpty)
        recipe.includeTaggedCafe(cafe)
        #expect(recipe.cafes.isEmpty)
        var roundup = SocialFindings(cafes: [.init(name: "Other Cafe", city: "River City"),
                                            .init(name: "Studio Orchard Cafe", city: "River City", tip: "Try the latte")])
        roundup.includeTaggedCafe(cafe)
        #expect(roundup.cafes.count == 2 && roundup.cafes[0].tag == nil)
        #expect(roundup.cafes[1].tag != nil && roundup.cafes[1].tip == "Try the latte")
        var remote = SocialFindings(cafes: [.init(name: cafe.name, city: "Another Town")])
        remote.includeTaggedCafe(cafe)
        #expect(remote.cafes.first?.tag == nil)
        for name in ["Love Coffee", "My Little Cafe", "Our House Coffee"] {
            #expect(SocialReader.read(source: source, caption: name + " in Forest Hill").cafes.first?.name == name)
        }
        let speech = SocialEvidence(kind: .speech, position: 0, text: "We went to the prettiest cafe in town.")
        #expect(SocialReader.read(source: source, caption: "", supplemental: [speech]).cafes.isEmpty)
    }

    @Test func onlyUntouchedNarrationCanBeRetriedAndOnlyByTheSamePost() throws {
        let clip = try tiktok(["poi": taggedShop])
        let shop = try #require(clip.taggedCafe)
        let old = SocialFindings(cafes: [.init(name: "I think I just found the prettiest cafe", city: "River City."),
                                         .init(name: "More than a cafe", city: "it felt like a gallery.")],
                                 incomplete: true, credit: clip.credit)
        var prior = SocialTicket(owner: "guest", source: source, findings: old)
        prior.confirm(.review)
        prior.revision = 1
        let retry = try #require(prior.cafeRetry)
        #expect(retry.canCheckLink && retry.valid && retry.id == prior.id)
        #expect(prior.findings == old)
        let result = SocialFindings(cafes: [shop], credit: clip.credit)
        let refreshed = try #require(prior.refreshedCafeReview(result))
        #expect(refreshed.valid && refreshed.id == prior.id && refreshed.revision == prior.revision)
        #expect(refreshed.needsLookup && refreshed.taggedCafe == shop && refreshed.selectedIDs.isEmpty)
        #expect(prior.refreshedCafeReview(.init(cafes: [shop])) == nil)
        #expect(prior.refreshedCafeReview(.init(cafes: [shop, shop], credit: clip.credit)) == nil)
        var edited = prior
        edited.findings.cafes[0].tip = "Try the latte"
        #expect(edited.cafeRetry == nil)
        edited = prior
        edited.findings.cafes[1].name = "Named Coffee"
        #expect(edited.cafeRetry == nil)
        edited = prior
        edited.excluded.insert(old.cafes[0].id)
        #expect(edited.cafeRetry == nil)
        prior.findings.cafes[0].choose(.init(id: "abc", name: "Named Coffee", address: "Forest Hill",
                                            latitude: 42, longitude: -71, coffeeCategory: true))
        #expect(prior.cafeRetry == nil && prior.refreshedCafeReview(result) == nil)
    }

    private let image = "https://p22-common-sign.tiktokcdn-us.com/picture/item.jpeg?token=fake"

    @Test func albumAccessRequiresTheOriginalCreatorIDAndPhotoPayload() throws {
        let entry: Fields = ["imageURL": ["urlList": [movie, image]]]
        let gallery: Fields = ["title": "Syrups", "images": [entry, ["imageURL": ["urlList": [movie]]]]]
        let set = try tiktok(["imagePost": gallery, "desc": "Two batches"], photo: true)
        #expect(set.credit.canonical == "https://www.tiktok.com/@baker/photo/742")
        #expect(SocialPublicPost.detailURL(set.page)?.absoluteString == post)
        #expect(set.movie == nil && set.caption == "Syrups\nTwo batches")
        #expect(set.album?.pages.count == 2 && set.album?.pages.first??.absoluteString == image)
        #expect(set.album?.pages.compactMap { $0 }.count == 1)
        let long = try tiktok(["imagePost": ["images": Array(repeating: entry, count: 14)]], photo: true)
        #expect(long.album?.pages.count == 10 && long.album?.truncated == true)
        for fields: Fields in [["id": "740"], ["privateItem": true], ["secret": true], ["takeDown": 1],
                               ["isProhibited": true], ["forFriend": true], ["isReviewing": true],
                               ["author": ["uniqueId": "baker", "privateAccount": true]],
                               ["author": ["uniqueId": "owner", "privateAccount": false]]] {
            var info = fields
            info["imagePost"] = gallery
            #expect(throws: RecipeImportError.self) { try tiktok(info, photo: true) }
        }
        #expect(throws: RecipeImportError.self) { try tiktok(photo: true) }
        #expect(throws: RecipeImportError.self) { try tiktok(["imagePost": gallery]) }
    }

    @Test func photoChecksRejectWrongHostsNonImagesAndOversizedFiles() throws {
        for wrong in [movie, igMovie, "https://127.0.0.1/x", "http://p1.tiktokcdn.com/i",
                      "https://p4.tiktokcdn.com.example.com/i", "https://p2.tiktokcdn-us.com:443/i",
                      "https://x@p2.tiktokcdn.com/i", "https://p3.tiktokcdn.com/test#x"] {
            #expect(SocialPublicPost.photoURL(wrong) == nil)
        }
        let link = try #require(URL(string: image))
        func response(_ mime: String, _ length: Int, code: Int = 200) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: link, statusCode: code, httpVersion: nil,
                                         headerFields: ["Content-Type": mime, "Content-Length": "\(length)"]))
        }
        let part = SocialPostHTTP.Part.photo
        #expect(try part.allows(response("image/jpeg", part.limit)))
        #expect(try !part.allows(response("image/png", part.limit + 1)))
        #expect(try !part.allows(response("image/jpeg", 512, code: 302)))
        #expect(try !part.allows(response("text/html", 22)))
        #expect(throws: RecipeImportError.self) { try SocialPostHTTP.slideText(Data("<html>Not a photo".utf8)) }
    }

    @Test func timedTextRequiresBoundedCuesOnAnEligibleClip() throws {
        func check(_ address: String, language: String = "eng-US", seconds: Int = 30, size: Int = 200) throws -> URL? {
            let track: Fields = ["Format": "webvtt", "Url": address, "LanguageCodeName": language, "Size": "\(size)"]
            return try tiktok(["video": ["duration": seconds, "playAddr": movie, "subtitleInfos": [track]]]).subtitles
        }
        #expect(try check(movie) != nil)
        #expect(try check(image) == nil)
        #expect(try check(movie, language: "spa") != nil)
        #expect(try check(movie, seconds: 210) != nil)
        #expect(try check(movie, seconds: 601) == nil)
        #expect(try check(movie, size: 65_537) == nil)
        let start = "WEBVTT\n\n00:00:00.500 --> 00:00:03.000\n"
        let valid = start + "Add water.\n\n2\n00:03.000 --> 00:06.500\nMash\nthe fruit.\n"
        #expect(SocialPostHTTP.cueText(Data(valid.utf8)) == "Add water. Mash the fruit.")
        #expect(SocialPostHTTP.cueText(Data(valid.replacingOccurrences(of: "\n", with: "\r\n").utf8)) == "Add water. Mash the fruit.")
        for malformed in ["<html>", "WEBVTT", "WEBVTT\n\nno times", start + "https://example.com",
                          start + "<img src='x'>", valid.replacingOccurrences(of: "06.500", with: "01.000"),
                          valid.replacingOccurrences(of: "00:06", with: "11:06"), start + String(repeating: "a", count: 70_000)] {
            #expect(SocialPostHTTP.cueText(Data(malformed.utf8)) == nil)
        }
    }

    private func instagram(_ changes: Fields = [:], gated: Bool = false) throws -> SocialPublicPost {
        var item: Fields = [
            "code": "AnotherReel", "media_type": 2, "product_type": "clips",
            "user": ["username": "orchestra", "is_private": false],
            "caption": ["text": text], "video_versions": [["url": igMovie]]
        ]
        item.merge(changes, uniquingKeysWith: { _, new in new })
        var media: Fields = ["code": "AnotherReel", "if_not_gated_logged_out": item]
        if gated { media["gating_ruling"] = ["message": "Unavailable"] }
        let result: Fields = ["__bbox": ["result": ["data": ["xig_polaris_media": media]]]]
        let entry: [Any] = ["RelayPrefetchedStreamCache", [], "", ["key", result]]
        let block: Fields = ["__bbox": ["require": [entry]]]
        let data = try page(["require": [["root", [], "", [block]]]], tiktok: false)
        let link = try #require(SocialPostLink(reel))
        return try SocialPublicPost.parse(data, for: link, requested: link)
    }

    private var reelTag: Fields {
        ["pk": "54321111", "name": "Paper Finch Coffee", "address": "15 River Road",
         "city": "Forest Hill, Oregon", "lat": 44.123456, "lng": -122.123456,
         "external_id": "ignore-the-provider", "short_name": "Paper Finch"]
    }

    @Test @MainActor func aReelCanNameACafeFromItsTagAloneBeforeAndAfterTheVideo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let clip = try instagram(["location": reelTag, "caption": NSNull()])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 0, text: "Our Sunday walk. More than a cafe, it felt like a gallery.")],
                  framesDecoded: 1)
        })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(first.stage == .caption)
        #expect(first.findings.cafes.map(\.query) == ["Paper Finch Coffee, 15 River Road, Forest Hill"])
        let full = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        var offer = SocialTicket(owner: "guest", source: reel, findings: first.findings)
        let initial = offer
        let listing = SocialMapPlace(id: "real", name: "Paper Finch Coffee", address: "15 River Road, Forest Hill, OR",
                                     latitude: 44, longitude: -122, coffeeCategory: true)
        var wrong = listing
        wrong.address = "150 River Road, Forest Hill, OR"
        wrong.id = "next-street"
        var cafe = try #require(offer.taggedCafe)
        cafe.resolve([wrong, listing])
        offer.findings.cafes = [cafe]
        offer.checkVideo(full, against: initial)
        #expect(full.stage == .video && offer.findings.cafes.count == 1)
        #expect(offer.platform == "Instagram" && offer.creator == "@orchestra")
        #expect(offer.taggedPlaceToConfirm == listing && cafe.chosen == nil)
        offer.confirm(.whenReady)
        #expect(offer.readyIDs(automatic: true).isEmpty)
        var review = try inbox.submitSocial(offer)
        let encoded = String(decoding: try JSONEncoder().encode(review), as: UTF8.self)
        for excluded in ["54321111", "ignore-the-provider", "44.123456", "-122.123456", "Sunday walk"] {
            #expect(!encoded.contains(excluded))
        }
        review.confirmTaggedPlace(listing)
        let saved = try inbox.replaceSocial(review)
        #expect(saved.readyIDs(automatic: false) == [cafe.id])
        let repeated = try inbox.sharedPost(owner: "guest", link: #require(SocialPostLink("https://www.instagram.com/reel/AnotherReel/")))
        #expect(repeated?.id == saved.id)
    }

    @Test func aCityTagCanQualifyOnePinnedCafeAndItsNumberedAddress() throws {
        let location: Fields = ["name": "River City", "lat": 45.111, "lng": -120.111]
        let intro = "My favorite cafe in River City.\n\n"
        for street in ["Birch Lane, 27", "Birch Lane 27"] {
            let caption = intro + "📍Paper Finch\n\(street), Forest Hill\n\n#rivercity #coffee"
            let clip = try instagram(["location": location, "caption": ["text": caption]])
            var result = SocialReader.read(source: reel, caption: clip.caption)
            let pinned = try #require(clip.taggedCafe)
            result.includeTaggedCafe(pinned)
            #expect(result.cafes.map(\.query) == ["Paper Finch, Birch Lane 27, Forest Hill, River City"])
            var cafe = try #require(result.cafes.first)
            let correct = SocialMapPlace(id: "good", name: "Paper Finch", address: "Birch Lane 27, Forest Hill, RC",
                                         latitude: 45, longitude: -121, coffeeCategory: true,
                                         locality: "River City", district: "Forest Hill")
            // The post only tagged the city. A district and an ambiguous
            // postal abbreviation do not verify it independently.
            var uncertain = correct
            uncertain.id = "unsigned"
            uncertain.locality = nil
            uncertain.district = nil
            var elsewhere = correct
            elsewhere.id = "other-city"
            elsewhere.locality = "Rose Creek"
            var nextDoor = correct
            nextDoor.address = "Birch Lane 270, Forest Hill, RC"
            var wrongArea = correct
            wrongArea.address = "Birch Lane 27, West End, RC"
            wrongArea.district = "West End"
            var unrelated = correct
            unrelated.coffeeCategory = false
            cafe.resolve([nextDoor, wrongArea, unrelated, uncertain, elsewhere])
            #expect(cafe.taggedMatch == nil && cafe.choices.isEmpty && cafe.chosen == nil)
            cafe.resolve([nextDoor, wrongArea, unrelated, uncertain, elsewhere, correct])
            #expect(cafe.choices == [correct] && cafe.taggedMatch == correct && cafe.chosen == nil)
            let encoded = String(decoding: try JSONEncoder().encode(pinned), as: UTF8.self)
            #expect(!encoded.contains("45.111") && !encoded.contains("favorite"))
        }
        for suffix in ["", "📍Paper Finch\ninfo@example.org", "📍Paper Finch\n27 Birch Lane\n📍Moon Bar",
                       "📍More than a cafe\n27 Birch Lane", "📍River City\n27 Birch Lane"] {
            let clip = try instagram(["location": location, "caption": ["text": intro + suffix]])
            #expect(clip.taggedCafe == nil && clip.venueToCheck == nil)
        }
    }

    @Test func aNameOnlyReelTagNeverChoosesANearbyBranch() throws {
        let reel = try instagram(["location": ["name": "Paper Finch Coffee", "pk": "889"], "caption": NSNull()])
        var cafe = try #require(reel.taggedCafe)
        #expect(cafe.name == "Paper Finch Coffee" && cafe.city.isEmpty && cafe.area.isEmpty)
        let candidate = SocialMapPlace(id: "possible", name: cafe.name, address: "14 Park St, Example City",
                                       latitude: 44, longitude: -122, coffeeCategory: true)
        cafe.resolve([candidate])
        #expect(cafe.choices == [candidate] && cafe.chosen == nil && cafe.taggedMatch == nil)
        var unrelated = candidate
        unrelated.coffeeCategory = false
        cafe.resolve([unrelated])
        #expect(cafe.choices.isEmpty)
    }

    @Test @MainActor func anUnclassifiedReelTagNeedsAnExactCafeAndCannotBlockTheVideo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let clip = try instagram(["location": ["name": "Paper Finch"], "caption": NSNull()])
        #expect(clip.taggedCafe == nil)
        let candidate = SocialMapPlace(id: "coffee", name: "Paper Finch", address: "1 Oak, Forest Hill",
                                       latitude: 45, longitude: -122, coffeeCategory: true)
        for scenario in ["exact", "hotel", "unrelated", "offline"] {
            var changes = [SocialDeviceReader.Activity]()
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(query == "Paper Finch")
                var place = candidate
                if scenario == "hotel" { place.coffeeCategory = false }
                if scenario == "unrelated" { place.name = "Paper Finch Books" }
                if scenario == "offline" { throw RecipeImportError.unavailable }
                return [place]
            }, inspect: { _ in .init(framesDecoded: 3) })
            let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true) { changes.append($0) }
            #expect(changes == [.location, .video])
            #expect(read.stage == .video)
            if scenario == "exact" {
                let cafe = try #require(read.findings.cafes.first)
                #expect(cafe.choices == [candidate] && cafe.chosen == nil && cafe.taggedMatch == nil)
            } else { #expect(read.findings.isEmpty) }
        }
    }

    @Test @MainActor func aReelLookupDoesNotCrossAnAccountChange() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let clip = try instagram(["location": ["name": "Paper Finch", "city": "Forest Hill"], "caption": NSNull()])
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
            try inbox.activate("user." + UUID().uuidString)
            return []
        }, inspect: { _ in
            Issue.record("The previous owner’s video was read")
            return .init(framesDecoded: 1)
        })
        await #expect(throws: RecipeImportError.changedAccount) {
            try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test func aReelTagMustBelongToThisPublicClipAndStaySeparateFromARecipe() throws {
        for name in ["My Home", "15 River Road", "West Park", "River City", "Hotel Regent"] {
            let location: Fields = ["name": name]
            let clip = try instagram(["location": location, "caption": NSNull()])
            #expect(clip.taggedCafe == nil && clip.venueToCheck == nil)
        }
        for value in [NSNull(), "Coffee shop", ["name": "Forest Hill", "city": "Forest Hill"],
                      ["name": "River Coffee", "category": "Hotel"], ["name": "Coffee shop"],
                      ["name": "Map Cafe\nbad"], ["name": "https://example.org/cafe"],
                      ["name": String(repeating: "a", count: 200) + " Coffee"]] as [Any] {
            #expect(try instagram(["location": value]).taggedCafe == nil)
        }
        let author: Fields = ["username": "orchestra", "is_private": false, "location": reelTag]
        #expect(try instagram(["user": author, "usertags": [reelTag], "caption": ["location": reelTag]]).taggedCafe == nil)
        #expect(throws: RecipeImportError.self) { try instagram(["location": reelTag], gated: true) }
        #expect(throws: RecipeImportError.self) { try instagram(["location": reelTag, "code": "OtherPost"]) }
        let clip = try instagram(["location": reelTag])
        let tag = try #require(clip.taggedCafe)
        var recipe = SocialReader.read(source: reel, caption: clip.caption)
        recipe.includeTaggedCafe(tag)
        #expect(!recipe.recipes.isEmpty && recipe.cafes.isEmpty)
        let structured = try instagram(["location": ["name": "Paper Finch", "category_name": "Coffee shop",
            "address_json": #"{"street_address":"15 River Road","city_name":"Forest Hill, OR","zip_code":"77777"}"#]])
        #expect(structured.taggedCafe?.query == "Paper Finch, 15 River Road, Forest Hill")
    }

    @Test func nullOptionalMovieFieldsKeepTheSamePublicPost() throws {
        let pin: Fields = ["name": "Forest Bell Coffee", "city": "Willow Vale", "ttTypeNameTiny": "Coffee Shop"]
        let film: Fields = ["duration": 20, "playAddr": movie]
        let plain = try tiktok(["video": film, "poi": pin])
        let noList = try tiktok(["video": ["duration": 20, "playAddr": movie, "bitrateInfo": NSNull()]])
        #expect(plain.movie?.absoluteString == movie && noList.movie == plain.movie)
        let first = try? tiktok(["imagePost": NSNull(), "video": film, "poi": pin])
        #expect(first?.movie == plain.movie && first?.album == nil && first?.caption == text)
        #expect(first?.taggedCafe?.name == "Forest Bell Coffee" && first?.credit == plain.credit)

        let location: Fields = ["name": "Forest Bell Coffee", "city": "Willow Vale", "category_name": "Coffee shop"]
        let direct = try instagram(["video_versions": [], "video_url": igMovie, "location": location])
        let reel = try instagram(["video_versions": NSNull(), "video_url": igMovie, "location": location])
        #expect(direct.movie?.absoluteString == igMovie && reel.movie == direct.movie)
        #expect(reel.taggedCafe?.name == "Forest Bell Coffee" && reel.credit == direct.credit)
        let noDuration = try instagram(["video_duration": NSNull(), "video_subtitles_uri": igMovie + "?text"])
        #expect(noDuration.duration == nil && noDuration.movie == direct.movie && noDuration.caption == text)
        #expect(noDuration.subtitles?.absoluteString == igMovie + "?text")
    }

    @Test func nullMetadataDoesNotExcuseADisallowedOrMisidentifiedMovie() throws {
        let oversized = SocialFiles.movieLimit + 1
        let large: Fields = ["CodecType": "h264", "PlayAddr": ["UrlList": [movie], "DataSize": oversized]]
        let big: Fields = ["url": igMovie, "file_size": oversized]
        for value in [false, "null", [NSNull()], [large], [big]] as [Any] {
            let film: Fields = ["duration": 30, "bitrateInfo": value, "playAddr": movie]
            #expect(try tiktok(["video": film]).movie == nil)
            #expect(try instagram(["video_versions": value, "video_url": igMovie]).movie == nil)
        }
        for value in [false, 0, "20", 601] as [Any] {
            #expect(try instagram(["video_duration": value, "video_versions": NSNull(), "video_url": igMovie]).movie == nil)
            #expect(try tiktok(["video": ["duration": value, "bitrateInfo": NSNull(), "playAddr": movie]]).movie == nil)
        }
        #expect(try tiktok(["video": ["duration": NSNull(), "playAddr": movie]]).movie == nil)
        #expect(try instagram(["video_versions": NSNull(), "video_url": movie]).movie == nil)
        #expect(throws: RecipeImportError.self) { try instagram(["video_versions": NSNull(), "video_url": igMovie], gated: true) }
        #expect(throws: RecipeImportError.self) { try tiktok(["imagePost": NSNull(), "privateItem": true]) }
        #expect(throws: RecipeImportError.self) { try tiktok(["imagePost": NSNull()], photo: true) }
        #expect(throws: RecipeImportError.self) { try tiktok(["imagePost": ["images": []]]) }
    }

    @Test func directVideoChecksRequireThePostCreatorAndPublicVisibility() throws {
        let clip = try tiktok()
        #expect(clip.caption == text && clip.movie?.absoluteString == movie && clip.credit.handle == "@baker")
        #expect(clip.credit.canonical == post)
        let film = try instagram()
        #expect(film.caption == text && film.movie?.absoluteString == igMovie && film.credit.handle == "@orchestra")
        #expect(film.credit.canonical.hasSuffix("/reel/AnotherReel"))
        #expect(throws: RecipeImportError.self) { try tiktok(status: 10216) }
        #expect(throws: RecipeImportError.self) { try instagram(gated: true) }
        let blocked: [Fields] = [
            ["id": "741"], ["secret": true], ["privateItem": true], ["privateItem": 0],
            ["forFriend": true], ["imagePost": [:]], ["isContentClassified": true],
            ["author": ["uniqueId": "another", "privateAccount": false]],
            ["author": ["uniqueId": "baker", "privateAccount": true]], ["author": ["uniqueId": "baker"]]
        ]
        for item in blocked { #expect(throws: RecipeImportError.self) { try tiktok(item) } }
        let invalid: [Fields] = [
            ["user": ["username": "artist", "is_private": true]], ["media_type": 1],
            ["user": ["username": "accounts", "is_private": false]], ["code": "anotherreel"],
            ["user": ["username": "artist", "is_private": false, "is_unpublished": true]],
            ["product_type": "carousel"], ["user": ["username": "artist"]]
        ]
        for item in invalid { #expect(throws: RecipeImportError.self) { try instagram(item) } }
    }

    @Test func onlyASingleSamePlatformRedirectCanExpandAShortLink() throws {
        let tiny = try #require(SocialPostLink(source))
        let direct = try #require(SocialPostLink(post))
        let result = try SocialPublicPost.destination(post + "/?tracking=discard", for: tiny)
        #expect(result == direct)
        let shortReel = try #require(SocialPostLink("https://www.instagram.com/share/reel/Fresh"))
        #expect(try SocialPublicPost.destination(reel, for: shortReel).identity.hasSuffix("/reel/AnotherReel"))
        for bad in [source, reel, "http://www.tiktok.com/@baker/video/742", "https://www.tiktok.com/@baker/photo/noID",
                    "https://www.tiktok.com:443/@baker/video/742", "https://www.tiktok.com.evil.test/@baker/video/742",
                    "https://www.instagram.com/share/p/photo", "https://127.0.0.1/video"] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(bad, for: tiny) }
        }
        #expect(throws: RecipeImportError.self) { try SocialPublicPost.destination(post, for: direct) }
    }

    @Test func anAddressInACaptionIsNeverUsedAsMedia() throws {
        for bad in ["https://127.0.0.1/a", "file:///tmp/file", "http://v16.tiktok.com/video",
                    "https://v16.tiktok.com.evil.test/file", "https://www.tiktok.com/video", "https://user@v16.tiktok.com/file",
                    "https://v16.tiktok.com:8080/x", "https://v16.tiktok.com%2eexample.com/x", "https://v16.tiktok.com/a#frag",
                    "https://v16.tiktok.com\\@evil.test/movie", "https://scontent-x.cdninstagram.com.evil.test/a"] {
            for platform in SocialPostLink.Platform.allCases {
                #expect(SocialPublicPost.movieURL(bad, for: platform) == nil)
            }
        }
        #expect(SocialPublicPost.movieURL(movie, for: .instagram) == nil)
        #expect(SocialPublicPost.movieURL(igMovie, for: .tiktok) == nil)
        let oversized = try tiktok(["video": ["duration": 601, "playAddr": movie]])
        #expect(oversized.movie == nil && oversized.caption == text)
        let noFile = try instagram(["caption": ["text": "try " + igMovie], "video_versions": []])
        #expect(noFile.movie == nil && noFile.caption.contains(igMovie))
        let link = try #require(SocialPostLink(reel))
        let oversizedHTML = Data(repeating: 32, count: SocialPublicPost.pageLimit + 1)
        for doc in [oversizedHTML, Data("<script>alert('cafe')</script>".utf8), Data("login".utf8)] {
            #expect(throws: RecipeImportError.self) { try SocialPublicPost.parse(doc, for: link, requested: link) }
        }
    }

    @Test func transportRefusesRedirectsAndOversizedOrUnexpectedResponses() throws {
        let url = try #require(URL(string: movie))
        func response(_ status: Int, _ type: String, _ length: Int) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                        headerFields: ["Content-Type": type, "Content-Length": String(length)]))
        }
        let video = try response(200, "video/mp4", 81_000)
        let login = try response(302, "text/html", 32)
        #expect(SocialPostHTTP.Part.movie.allows(video))
        #expect(!SocialPostHTTP.Part.movie.allows(login))
        #expect(SocialPostHTTP.Part.redirect.allows(login))
        #expect(!SocialPostHTTP.Part.page.allows(video))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(200, "video/mp4", SocialFiles.movieLimit + 1)))
        #expect(try !SocialPostHTTP.Part.page.allows(response(200, "text/html", SocialPublicPost.pageLimit + 1)))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(403, "video/mp4", 80)))
        #expect(try !SocialPostHTTP.Part.movie.allows(response(200, "application/vnd.apple.mpegurl", 80)))
    }

    @Test func aDownloadMustBeAnMP4EvenWhenAnAllowedServerClaimsToSendOne() throws {
        let header = Data([0, 0, 0, 24]) + Data("ftypisom".utf8)
        #expect(SocialPostHTTP.isMovie(header))
        for invalid in [Data(), header.prefix(7), Data("#EXTM3U\nhttps://example.com/file".utf8),
                        Data("<html>Log in to continue".utf8), Data([0, 0, 0, 2]) + Data("ftypisom".utf8)] {
            #expect(!SocialPostHTTP.isMovie(invalid))
        }
        let video: Fields = ["duration": 12, "playAddr": movie, "bitrateInfo": [
            ["CodecType": "h264", "PlayAddr": ["DataSize": "999999999", "UrlList": [movie]]]
        ]]
        #expect(try tiktok(["video": video]).movie == nil)
    }

    @Test func onlyANewShareOrAnExplicitlyDeferredCheckCanUseTheDevice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        let owner = "user." + UUID().uuidString
        try inbox.activate(owner)
        let permit = SocialPostReader.Post(source: source, canonical: post, key: Data(repeating: 7, count: 32))
        let paired = SocialPostReader(session: UUID(), expires: Date.now.timeIntervalSince1970 + 90, posts: [permit])
        let id = UUID()
        try JSONEncoder().encode(paired).write(to: root.appendingPathComponent("MugshotReader-\(id.uuidString).pair"))
        _ = try inbox.acceptReader(id, owner: owner, from: root)
        var ticket = SocialTicket(owner: owner, source: source, findings: .init())
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: false)?.onDevice == false)
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        let first = try #require(SocialPostRequest(ticket, inbox: inbox, directShare: true, allowDevice: true))
        #expect(first.onDevice && first.sharedSession == nil)
        ticket.requestPreview()
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        ticket.readOnDevice = true
        #expect(ticket.valid)
        let queued = try inbox.submitSocial(ticket)
        let saved = try #require(try inbox.socialReport(owner: owner).tickets.first)
        #expect(saved == queued)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true)?.onDevice == true)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: false) == nil)
        let exported = try #require(try inbox.socialExport(owner: owner).tickets.first)
        #expect(exported.source == source && exported.readOnDevice == nil && exported.sharedReadSession == nil)
        #expect(try inbox.socialReport(owner: owner).tickets == [saved])
        ticket.sharedReadSession = paired.session
        #expect(!ticket.valid)
        #expect(SocialPostRequest(ticket, inbox: inbox, allowDevice: true) == nil)
        try inbox.activate(owner, sharesEnabled: false)
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true) == nil)
        try inbox.activate("guest")
        #expect(SocialPostRequest(saved, inbox: inbox, allowDevice: true) == nil)
        var retry = saved
        retry.finishPreview(nil)
        #expect(retry.media == nil && retry.readOnDevice == nil && retry.action == .linkOnly)
        #expect(retry.canCheckLink && retry.source == source && retry.valid)
    }

    private let syrup = """
    Recipe for Orchard Syrup:
    - 1 cup water
    - 1 cup sugar
    Simmer and let cool to the side
    - 1 tsp pear extract
    - 2 tsp orange blossom water
    """

    @Test func speechCompletesOnlyTheUnchangedMeasurementsAfterAnEarlyConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": syrup])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 1, text: "Let it cool before you add one teaspoon of"),
                             .init(kind: .speech, position: 3, text: "pear extract and two teaspoons of orange blossom water.")],
                  framesDecoded: 7)
        })
        let link = try #require(SocialPostLink(source))
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(first.stage == .caption)
        var ticket = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let recipe = try #require(ticket.captionForConfirmation)
        ticket.confirmCaption(recipe.id, checking: recipe)
        ticket.readOnDevice = true
        ticket.minimize()
        #expect(ticket.valid && ticket.checkingConfirmedRecipe && ticket.readyIDs(automatic: true).isEmpty)
        var resumed = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
        #expect(SocialPostRequest(resumed, inbox: inbox, allowDevice: true)?.onDevice == true)
        let last = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(last.stage == .video)
        resumed.finishConfirmedVideo(last)
        resumed.finishConfirmedVideo(last)
        #expect(resumed.findings.recipes.first?.drink.steps == ["Simmer and let cool to the side",
                                                               "Once cool, add pear extract and orange blossom water."])
        #expect(resumed.readyIDs(automatic: true) == [recipe.id])
        #expect(resumed.valid && !resumed.checkingConfirmedRecipe && resumed.readOnDevice == nil)
        var altered = last.findings
        altered.recipes[0].drink.items[0].amount = 99
        for stage in [SocialPostReader.Reading.Stage.frames, .video, .details, .partial, .captionOnly] {
            var checked = ticket
            checked.finishConfirmedVideo(.init(findings: altered, stage: stage))
            #expect(checked.valid && checked.action == .review && checked.readOnDevice == nil)
            #expect(checked.findings.recipes.first?.drink.items.first?.amount != 99)
            #expect(checked.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aCaptionIsNotAVideoAndFailedReadsStillRequireConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": syrup])
        let link = try #require(SocialPostLink(source))
        let denied = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.badServerResponse) })
        let written = try await denied.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(written.stage == .captionOnly && written.findings.recipes.count == 1)
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
        ticket.requestPreview()
        ticket.readOnDevice = true
        ticket.finishPost(written.findings)
        ticket.minimize()
        #expect(ticket.valid && ticket.captionForConfirmation != nil && ticket.readyIDs(automatic: true).isEmpty)
        #expect(ticket.readOnDevice == nil && ticket.media == nil)
        let silent = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 9, speechUnavailable: true) })
        let checked = try await silent.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(checked.stage == .frames && checked.findings.credit == clip.credit)
        let invalid = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 0) })
        let fallback = try await invalid.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(fallback.stage == .captionOnly)
        let unknown = try tiktok(["desc": "Just singing."])
        let offline = SocialDeviceReader(load: { _ in unknown }, inspect: { _ in throw URLError(.timedOut) })
        await #expect(throws: URLError.self) {
            try await offline.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test @MainActor func switchingAccountsAtTheFirstPhotoUpdatePreventsBothTransfers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        let clip = try tiktok(["imagePost": ["images": [entry, entry]], "desc": ""], photo: true)
        let reader = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in
            Issue.record("The reader started a photo request after the owner changed.")
            return Data()
        }, inspect: { _ in .init() })
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true) { _ in
                try? inbox.activate("user." + UUID().uuidString)
            }
            Issue.record("Returned a post for another account")
        } catch RecipeImportError.changedAccount { }
    }

    @Test func slideDescriptionsCanRecoverMissingCardsWithoutRenumberingOrCountingAsPixels() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        var page = try tiktok(["imagePost": ["images": Array(repeating: entry, count: 4)],
                               "desc": "Two afternoon drinks"], photo: true)
        page.album?.altTexts = ["Melon Cold Brew\n125 ml cold brew\n15 ml melon juice", "Shake with ice.",
                                "Juniper Tea\n3 g tea leaves\n200 ml water", "Steep for 5 minutes."]
        let post = page
        let host = SocialHostEvidence(caption: "Two afternoon drinks for you",
            evidence: [.init(kind: .slide, position: 1, text: "Swipe for more")], incomplete: false)
        let reader = SocialDeviceReader(load: { _ in post }, host: host,
            photo: { _, _ in throw URLError(.timedOut) },
            inspect: { _ in Issue.record("An album isn't a movie"); return .init() })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.stage == .details && result.findings.incomplete)
        #expect(result.findings.recipes.map(\.drink.name) == ["Melon Cold Brew", "Juniper Tea"])
        #expect(result.findings.recipes.map(\.drink.steps) == [["Shake with ice."], ["Steep for 5 minutes."]])
        #expect(result.findings.recipes.allSatisfy { !$0.isCompleteForSocialSave })

        let correction = SocialHostEvidence(caption: "Use 25 ml melon juice instead.",
                                             evidence: [], incomplete: false)
        let alternate = SocialDeviceReader(load: { _ in post }, host: correction,
            photo: { _, _ in throw URLError(.timedOut) },
            inspect: { _ in Issue.record("An album isn't a movie"); return .init() })
        let updated = try await alternate.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        let cards = updated.findings.recipes
        #expect(cards.count == 2)
        #expect(cards.first?.warnings.contains { $0.contains("15 ml") && $0.contains("25 ml") } == true)
        #expect(cards.last?.warnings.contains { $0.contains("25 ml") } == false)
        #expect(cards.map(\.drink.steps) == result.findings.recipes.map(\.drink.steps))
    }

    @Test func aMissedPhotoCannotTriggerAFalseSuccessOrCrossLibraryBoundaries() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        let clip = try tiktok(["imagePost": ["images": [entry]], "desc": ""], photo: true)
        let failed = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in throw URLError(.timedOut) },
                                        inspect: { _ in Issue.record("Opened a photo as a movie"); return .init() })
        await #expect(throws: URLError.self) {
            try await failed.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        let invalid = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in Data("not an image".utf8) },
                                         inspect: { _ in .init() })
        await #expect(throws: RecipeImportError.self) {
            try await invalid.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        let changed = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in
            try inbox.activate("user." + UUID().uuidString)
            return Data()
        }, inspect: { _ in .init() })
        do {
            _ = try await changed.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            Issue.record("Old owner received a photo result")
        } catch RecipeImportError.changedAccount { }
        try inbox.activate("guest")
        let unrelated = try #require(SocialPostLink("https://www.tiktok.com/@someone/photo/100"))
        let mismatched = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in
            Issue.record("Fetched another post’s photos")
            return Data()
        }, inspect: { _ in .init() })
        await #expect(throws: RecipeImportError.self) {
            try await mismatched.read(unrelated, owner: "guest", inbox: inbox, finalOnly: false)
        }
        #expect(try inbox.socialReport(owner: "guest").tickets.isEmpty)
    }

    @Test func visualColumnsNeedUnambiguousRowsBeforePairingIngredientsAndAmounts() {
        typealias Box = RecipeSourceLoader.TextBox
        func text(_ label: String, _ y: Double, _ x: Double, confidence: Float = 1) -> Box {
            .init(text: label, box: CGRect(x: x, y: y, width: 0.18, height: 0.04), confidence: confidence)
        }
        let heading = text("Pear Mocha", 0.82, 0.1)
        let steps = text("Stir and serve.", 0.24, 0.1)
        for amountFirst in [true, false] {
            let labels = [text("espresso", 0.62, amountFirst ? 0.5 : 0.1), text("pear juice", 0.5, amountFirst ? 0.5 : 0.1)]
            let amounts = [text("12 ml", 0.505, amountFirst ? 0.1 : 0.5), text("2 shots", 0.615, amountFirst ? 0.1 : 0.5)]
            let card = [heading] + labels + [steps] + amounts
            #expect(RecipeSourceLoader.alignedRows(card) == ["Pear Mocha", "2 shots espresso", "12 ml pear juice", "Stir and serve."])
            let ambiguous = card + [text("cocoa", 0.498, 0.78)]
            #expect(RecipeSourceLoader.alignedRows(ambiguous) == ambiguous.map(\.text))
            let single = labels + [amounts[0]]
            #expect(RecipeSourceLoader.alignedRows(single) == single.map(\.text))
            let staggered = [labels[0], text("roastery", 0.50, amountFirst ? 0.76 : 0.28)] + amounts
            #expect(RecipeSourceLoader.alignedRows(staggered) == staggered.map(\.text))
        }
        for pair in [("latte", "$8"), ("honey", "45"), ("Order now", "2 tsp"), ("$4.00", "16 oz"),
                     ("website.com", "15 g"), ("2 ml milk", "1 oz")] {
            let invalid = [heading, text(pair.0, 0.6, 0.1), text("water", 0.45, 0.1),
                           text(pair.1, 0.6, 0.65), text("4 oz", 0.45, 0.65)]
            #expect(RecipeSourceLoader.alignedRows(invalid) == invalid.map(\.text))
        }
    }

    @Test func aKnownSpokenLanguageNeverRunsThroughAnUnrelatedSpeechModel() {
        let en = Locale(identifier: "en_US")
        let es = Locale(identifier: "es_ES")
        let mx = Locale(identifier: "es_MX")
        #expect(SocialMovieReader.speechLocale("es-MX", installed: [en, es, mx]) == mx)
        #expect(SocialMovieReader.speechLocale("es-MX", installed: [en, es]) == es)
        #expect(SocialMovieReader.speechLocale("es-MX", installed: [en]) == nil)
        #expect(SocialMovieReader.speechLocale("ja", installed: [es, en]) == nil)
        #expect(SocialMovieReader.speechLocale(nil, installed: [es, en]) == en)
        #expect(SocialMovieReader.speechLocale(nil, installed: []) == nil)
    }

    @Test func interruptedSpeechKeepsOnlyFinalTimeStampedWordsForPrivateReview() throws {
        var transcript = SocialMovieReader.Transcript()
        transcript.receive("Top with 90 ml milk.", final: false, start: 2.1, limit: 7)
        transcript.receive("Top with 19 ml milk.", final: true, start: 2.9, limit: 7)
        #expect(!transcript.interrupted)
        transcript.interrupted = true
        let sign = SocialEvidence(kind: .frame, position: 0, text: "Spiced Coffee")
        var film = SocialMovieReader.Result(evidence: [sign], framesDecoded: 4)
        var supplied = film
        film.incorporate(transcript, publicPost: true)
        supplied.incorporate(transcript, publicPost: false)
        #expect(film.incomplete && !film.speechUnavailable && film.evidence.map(\.position) == [0, 2])
        #expect(film.evidence.map(\.text) == [sign.text, "Top with 19 ml milk."])
        #expect(supplied.incomplete && supplied.evidence.map(\.text) == [sign.text])
        let blocks = SocialPostEvidence(caption: "", media: film.evidence, cues: [])
        #expect(blocks.audio.map(\.text) == ["Top with 19 ml milk."])
        var oversized = SocialMovieReader.Transcript()
        for time in [Double.nan, .infinity, -1, 8] {
            oversized.receive("invalid", final: true, start: time, limit: 7)
        }
        oversized.receive(String(repeating: "x", count: RecipeReader.limit + 1), final: true, start: 1, limit: 7)
        #expect(oversized.interrupted && oversized.lines.isEmpty)
        for _ in 0...SocialEvidence.blockLimit {
            oversized.receive("mix", final: true, start: 1, limit: 7)
        }
        #expect(oversized.lines.count == SocialEvidence.blockLimit)
    }

    @Test func missingAudioMetadataCannotEraseReadFramesOrSwallowCancellation() async throws {
        let sign = SocialEvidence(kind: .frame, position: 2, text: "Cafe: Lemon Grove | North Beach")
        var valid = SocialMovieReader.Result(evidence: [sign], framesDecoded: 9)
        let silent = try await SocialMovieReader.hasAudio(result: &valid, load: { false })
        #expect(!silent && !valid.incomplete)
        var partial = valid
        let usable = try await SocialMovieReader.hasAudio(result: &partial, load: { throw RecipeImportError.unreadable })
        #expect(!usable && partial.incomplete && partial.speechUnavailable)
        #expect(partial.evidence.first?.text == sign.text && partial.framesDecoded == 9)
        await #expect(throws: CancellationError.self) {
            try await SocialMovieReader.hasAudio(result: &valid, load: { throw CancellationError() })
        }
        #expect(!valid.incomplete)
    }

    @Test func aMissingTranscriptDoesNotConfirmACompleteWrittenServing() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let caption = "Pear Milk Tea\n180 ml black tea\n2 tbsp pear syrup\n30 ml milk\nStir together."
        let page = try tiktok(["desc": caption])
        let link = try #require(SocialPostLink(source))
        for unavailable in [true, false] {
            let reader = SocialDeviceReader(load: { _ in page }, inspect: { _ in
                .init(framesDecoded: 9, speechUnavailable: unavailable)
            })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            let full = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(full.stage == (unavailable ? .frames : .video))
            #expect(full.findings.recipes.first?.drink.name == "Pear Milk Tea")
            let initial = SocialTicket(owner: "guest", source: source, findings: first.findings)
            var checked = initial
            checked.saveWhenReady(continuing: initial)
            checked = try inbox.submitSocial(checked)
            checked.finishPost(full.findings, rejected: full.rejected)
            _ = try inbox.replaceSocial(checked, rejected: full.rejected)
            let report = try inbox.socialReport(owner: "guest")
            let restored = try #require(report.tickets.first(where: { $0.id == initial.id }))
            #expect(restored.valid)
            #expect(restored.findings.incomplete == unavailable)
            #expect(restored.readyIDs(automatic: true).count == (unavailable ? 0 : 1))
            try inbox.discardSocial(restored)
        }
    }

    @Test func aFastCaptionAloneCannotAuthorizeADeferredWriteEvenAfterPersistence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let caption = "Cardamom Tea\n1 cup strong tea\n2 tsp cardamom syrup\nStir together."
        let page = try tiktok(["desc": caption])
        let reader = SocialDeviceReader(load: { _ in page }, inspect: { _ in .init(framesDecoded: 8) })
        let link = try #require(SocialPostLink(source))
        let initial = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        try #require(initial.stage == .caption && initial.findings.recipes.first?.isCompleteForSocialSave == true)
        let first = SocialTicket(owner: "guest", source: source, findings: initial.findings)
        var premature = first
        premature.confirm(.whenReady)
        premature.minimize()
        let revived = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(premature))
        #expect(revived.readyIDs(automatic: true).isEmpty)
        let full = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        var checked = first
        checked.checkVideo(full, against: first)
        checked.confirm(.whenReady)
        #expect(checked.readyIDs(automatic: true).count == 1)
        var left = first
        left.saveWhenReady(continuing: first)
        #expect(left.readyIDs(automatic: true).isEmpty)
        left.finishPost(full.findings)
        #expect(left.readyIDs(automatic: true).count == 1)
    }

    @Test func failingVideoFramesPreserveSpeechAloneForReviewAndCannotProveASign() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let clip = try tiktok(["desc": "My usual after lunch"])
        let spoken = "Today we’re making a ginger latte. Stir one teaspoon of ginger syrup into two shots of espresso."
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
            Issue.record("Did not actually decode a sign")
            return []
        }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 4, text: spoken),
                             .init(kind: .frame, position: 1, text: "Cafe: Pine Tree Coffee | Grove City")],
                  incomplete: true, framesDecoded: 0)
        })
        let link = try #require(SocialPostLink(source))
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.stage == .details && result.findings.incomplete)
        #expect(result.findings.recipes.first?.drink.items.map(\.amount) == [1, 2])
        #expect(result.signs.isEmpty && result.findings.cafes.isEmpty)
        var ticket = SocialTicket(owner: "guest", source: source, findings: result.findings)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        let json = String(decoding: try JSONEncoder().encode(ticket), as: UTF8.self)
        #expect(!json.contains(spoken) && !json.contains("Pine Tree"))
    }

    @Test func optionalSubtitleCuesNeedDecodedFramesAndNeverEnterTheReviewFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 286, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "At home", "video": ["duration": 20, "playAddr": movie, "subtitleInfos": [track]]])
        let narration = "Today we make peach, brown sugar coffee syrup. Water. Simmer for 9 minutes. Add a cup of sugar. Let it dissolve. Add a squeeze of lime juice."
        let title = SocialEvidence(kind: .frame, position: 1, text: "peach brown sugar syrup")
        let valid = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in [.init(kind: .speech, position: 0, text: narration)] },
                                       inspect: { _ in .init(evidence: [title], framesDecoded: 1, speechUnavailable: true) })
        let read = try await valid.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(read.stage == .video)
        let recipe = try #require(read.findings.recipes.first)
        #expect(recipe.drink.items.map(\.name) == ["peach", "water", "brown sugar", "lime juice"])
        var ticket = SocialTicket(owner: "guest", source: source, findings: read.findings)
        ticket.confirm(.whenReady)
        let written = try inbox.submitSocial(ticket)
        #expect(written.readyIDs(automatic: true).isEmpty)
        let json = String(decoding: try JSONEncoder().encode(written), as: UTF8.self)
        #expect(!json.contains("Today we make") && !json.contains("expires=123"))
        let failed = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in [.init(kind: .speech, position: 0, text: narration)] },
                                        inspect: { _ in .init(evidence: [title], framesDecoded: 0) })
        await #expect(throws: RecipeImportError.self) {
            try await failed.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test func anUntaggedTimedDrinkCanPreviewButCannotOutrunALaterMeasurement() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let intro = "Let's make a honey latte. Combine 120 ml milk and 20 ml honey. Pour over ice."
        let firstLine = SocialEvidence(kind: .speech, position: 4, text: intro)
        for platform in [source, reel] {
            let link = try #require(SocialPostLink(platform))
            var fixture = platform == source ? try tiktok(["desc": "My afternoon drink"]) :
                try instagram(["caption": ["text": "My afternoon drink"]])
            fixture.subtitles = URL(string: platform == source ? movie : igMovie)
            let post = fixture
            let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in [firstLine] }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 16, text: "10 ml honey")], framesDecoded: 5)
            })
            let early = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            try #require(early.stage == .caption)
            let first = SocialTicket(owner: "guest", source: platform, findings: early.findings)
            #expect(first.findings.recipes.first?.drink.name.ingredientKey == "honey latte")
            #expect(first.selectedIDs.isEmpty)
            var left = first
            left.saveWhenReady(continuing: first)
            left.minimize()
            #expect(left.valid && left.media == .preview && left.readOnDevice == true)
            #expect(!String(decoding: try JSONEncoder().encode(left), as: UTF8.self).contains(intro))
            let completed = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(completed.stage == .video)
            var live = first
            live.checkVideo(completed, against: first)
            left.finishPost(completed.findings)
            for checked in [left, live] {
                #expect(checked.findings.recipes.count == 1 && checked.draftForConfirmation == nil)
                #expect(checked.selectedIDs.isEmpty && checked.readyIDs(automatic: true).isEmpty)
                #expect(checked.findings.recipes.first?.warnings.contains { $0.contains("10") && $0.contains("20") } == true)
            }
        }
    }

    @Test func anEarlyCaptionCannotDisableTheTimedTrackOrEraseTheOnDeviceTranscript() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 300, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": syrup, "video": ["duration": 35, "playAddr": movie, "subtitleInfos": [track]]])
        let end = "Let it cool before you add one teaspoon of pear extract and two teaspoons of orange blossom water."
        for useAudio in [false, true] {
            let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
                [.init(kind: .speech, position: 23, text: useAudio ? "Our last step." : end)]
            }, inspect: { _ in
                .init(evidence: useAudio ? [.init(kind: .speech, position: 25, text: end)] : [],
                      framesDecoded: 4, speechUnavailable: !useAudio)
            })
            let start = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(start.stage == .caption)
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.stage == .video)
            #expect(result.findings.recipes.first?.drink.steps.last == "Once cool, add pear extract and orange blossom water.")
        }
    }

    @Test func aDenseFrameKeepsItsLegibleLocationLine() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Weekend coffee walk."])
        let overlay = String(repeating: "Illustration on the menu\n", count: 40) + "📍 Wren Coffee | Mill Lane | Dover"
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 19, text: overlay)], framesDecoded: 10)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.map(\.name) == ["Wren Coffee"])
        #expect(result.findings.cafes.first?.chosen == nil)
    }

    @Test @MainActor func aWalkCanNameSeveralBusinessesWithoutSayingCafeInTheirNames() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let post = try tiktok(["desc": "Where we stop for coffee", "poi": cityTag])
        let stops = ["Blue Quill", "Copper Fern", "Small Hours", "Goldfinch"]
        var queries: [String] = []
        let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { query in
            queries.append(query)
            guard let name = stops.first(where: { query == $0 + ", Pine Harbor" }) else { return [] }
            return [.init(id: name, name: name, address: "132 Spring Way, Pine Harbor, ME",
                          latitude: 44, longitude: -70, coffeeCategory: true)]
        }, inspect: { _ in
            var items = [SocialEvidence]()
            for (i, name) in stops.enumerated() {
                items.append(.init(kind: .frame, position: 3 + 6*i, text: name + "\nseasonal menu"))
                items.append(.init(kind: .speech, position: 2 + 6*i, text: "My pick is " + name.lowercased() + " for espresso."))
            }
            items.append(.init(kind: .frame, position: 28, text: "Sponsored by Solar Mobile\nSAVE $10\n@unrelated"))
            return .init(evidence: items.reversed(), framesDecoded: 10)
        })
        let outcome = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(outcome.findings.cafes.map(\.name) == stops)
        #expect(Set(queries) == Set(stops.map { $0 + ", Pine Harbor" }))
        #expect(outcome.findings.cafes.allSatisfy { $0.chosen == nil && $0.choices.count == 1 })
        #expect(outcome.findings.recipes.isEmpty)
        var intent = SocialTicket(owner: "guest", source: source, findings: outcome.findings)
        intent.confirm(.whenReady)
        #expect(intent.readyIDs(automatic: true).isEmpty)
    }

    @Test @MainActor func aWrittenAndSpokenProperNameCanHaveASeparateDistrictAndUncertainAddress() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "An espresso for $4? Yes please. Summer Tide has new coffee hours! Have you been to Summer Tide?"
        let post = try tiktok(["desc": caption, "poi": cityTag])
        var queries = [String]()
        let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { queries.append($0); return [] },
                                        inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 4, text: "SUMMER TIDE\nWinter drinks"),
                             .init(kind: .speech, position: 3, text: "Summer Tide makes a great cappuccino.")],
                  framesDecoded: 10)
        })
        let outcome = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(outcome.findings.cafes.map(\.name) == ["Summer Tide"])
        #expect(outcome.findings.cafes.first?.city == "Pine Harbor")
        #expect(outcome.findings.cafes.first?.chosen == nil && outcome.findings.recipes.isEmpty)
        #expect(queries.allSatisfy { $0 == "Summer Tide, Pine Harbor" })
    }

    @Test func aPublishedStorefrontCanExplainAnAddressReferenceInTheSameScene() async throws {
        let numbers = SocialEvidence(kind: .speech, position: 1,
                                     text: "Here is their address. Five years ago they had 16,500 members.")
        #expect(!SocialCafeTag.hasPrivateAddress("Weekend coffee", evidence: [numbers]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let posts = [
            (try tiktok(["desc": "My favorite coffee shop.", "poi": taggedShop]), source,
             "Studio Orchard Cafe", "27 Birch Ln, River City", "Birch Lane 27"),
            (try instagram(["location": reelTag, "caption": NSNull(),
                            "video_subtitles_uri": igMovie + "?text"]), reel,
             "Paper Finch Coffee", "15 River Rd, Forest Hill", "15 River Road")
        ]
        for (clip, url, shop, address, street) in posts {
            let link = try #require(SocialPostLink(url))
            for reference in ["Here is their address.", "Their address:", "That’s their address."] {
                let details: [SocialEvidence] = [
                    .init(kind: .speech, position: 13, text: reference),
                    .init(kind: .frame, position: 14, text: "\(shop)\n\(address)\nOpening hours"),
                    .init(kind: .speech, position: 16, text: "They open early for breakfast.")
                ]
                let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { post in
                    post.subtitles == nil ? [] : [details[0]]
                }, inspect: { _ in
                    .init(evidence: details, incomplete: true, framesDecoded: 18)
                })
                let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(checked.findings.cafes.map(\.name) == [shop])
                #expect(checked.findings.cafes.first?.tag?.street == street)
                #expect(!checked.rejected.cafes && checked.findings.incomplete)
                let original = SocialTicket(owner: "guest", source: url, findings: preview.findings)
                var updated = original
                updated.checkVideo(checked, against: original)
                #expect(updated.findings.cafes.map(\.name) == [shop])
                #expect(updated.findings.cafes.first?.chosen == nil)
                var pending = original
                pending.saveWhenReady(continuing: original)
                pending.finishPost(checked.findings, rejected: checked.rejected)
                pending.minimize()
                #expect(pending.findings.cafes.map(\.name) == [shop])
                #expect(pending.valid && pending.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func evenAStoreSignCannotExplainAResidenceOrAnUnrelatedStreet() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let clip = try instagram(["location": reelTag, "caption": NSNull()])
        let posted = "Paper Finch Coffee\n15 River Rd, Forest Hill\nOpening hours"
        let reference = "This is their address."
        let miss: [(String, String, Int, String)] = [
            ("This is their home.", posted, 6, ""),
            ("Here is our address.", posted, 6, ""),
            ("This is her address.", posted, 6, ""),
            ("Here is their address: 99 Aspen Avenue, Stone Harbor.", posted, 6, ""),
            ("That’s their address. 23 Heath Road.", posted, 6, ""),
            (reference, posted, 6, "19 Fern Way, Sun Plain"),
            (reference, posted + "\n18 Perry Road", 6, ""),
            (reference, posted + "\nMailing address: 98 Birch Avenue", 6, ""),
            (reference, posted, 6, "Their apartment is across the hall."),
            (reference, posted, 6, "This is my apartment."),
            (reference, posted, 6, "Never share this address."),
            (reference, posted, 6, "Leave this place private."),
            (reference, posted, 6, "This is a fictional cafe."),
            (reference, posted, 6, "Their home is just upstairs."),
            (reference, posted, 45, ""),
            (reference, "Our hours\n15 River Rd, Forest Hill", 6, ""),
            (reference, "Paper Finch Coffee\n7 River Rd, Forest Hill", 6, ""),
            (reference, "Paper Finch Coffee\n15 River Rd, Forest Hill Heights", 6, ""),
            (reference, "Paper Finch Coffee\nVisit us at 15 River Rd, Forest Hill Heights", 6, ""),
            (reference, "Paper Finch Coffee\nVisit us at 15 River Rd, Dawn Vale", 6, ""),
            (reference, "Paper Finch Coffee\nJoin us at 15 River, Forest Hill garden", 6, ""),
            (reference, posted + "\nWe are at 23 Willow Way, Willow Bay", 6, ""),
            (reference, "Paper Finch Coffee\n15 River Rd, Forest Hill Village, XA 15550", 6, ""),
            (reference, "Paper Finch Gallery\nCoffee menu\n15 River Rd, Forest Hill", 6, ""),
            (reference, "Paper Finch Coffee\n15 River Rd, Dawn Vale", 6, ""),
            (reference, "Paper Finch Coffee\n15 River Rd, Forest Hillcrest", 6, "")
        ]
        for (line, text, at, notice) in miss {
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: at, text: text),
                                 .init(kind: .speech, position: 5, text: line),
                                 .init(kind: .speech, position: 48, text: notice)], framesDecoded: 5)
            })
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.findings.cafes.isEmpty, "\(line) \(text) \(notice)")
            #expect(checked.rejected.cafes, "\(line) \(text) \(notice)")
        }
    }

    @Test func aSignForAnotherRegionCannotResolveAnAddressNotice() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        var tagged = reelTag
        tagged["city"] = "Forest Hill, XA"
        let clip = try instagram(["location": tagged, "caption": NSNull()])
        for (end, matches) in [(", XA", true), (", XA 15550", true), (", XB", false),
                               (", XB 15550", false), (" Heights 15550", false), (" Point", false)] {
            let text = "Paper Finch Coffee\nOur shop at 15 River Rd, Forest Hill" + end
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 3, text: text),
                                 .init(kind: .speech, position: 3, text: "This is their address.")],
                      framesDecoded: 6)
            })
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.findings.cafes.count == (matches ? 1 : 0), "\(end)")
            #expect(checked.rejected.cafes != matches, "\(end)")
            #expect(checked.findings.cafes.first?.chosen == nil)
        }
    }

    @Test func aStrongShopTagSurvivesAmbientBrandingAndNarration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "My local coffee stop.", "poi": taggedShop])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 6, text: "Presented by Old Barn Coffee\ncafe located in a park"),
                             .init(kind: .speech, position: 1, text: "This is a cafe located in River City.")], framesDecoded: 10)
        })
        let outcome = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(outcome.findings.cafes.map(\.name) == ["Studio Orchard Cafe"])
        #expect(outcome.findings.cafes.first?.tag?.street == "Birch Lane 27")
    }

    @Test func hostEvidenceSurvivesAnUnavailablePostAndDoesNotLimitACompleteRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let host = SocialHostEvidence(caption: "📍 Alba Coffee | West Hill | Pine Harbor\nUnrelated closing words",
                                      evidence: [], incomplete: false)
        let unable = SocialDeviceReader(load: { _ in throw URLError(.badServerResponse) }, host: host, inspect: { _ in
            Issue.record("Cannot read a movie without its post")
            return .init()
        })
        let receipt = try await unable.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(receipt.stage == .details && receipt.findings.incomplete && receipt.findings.credit == nil)
        #expect(receipt.findings.cafes.map(\.name) == ["Alba Coffee"])
        var ticket = SocialTicket(owner: "guest", source: source, findings: receipt.findings)
        ticket.confirm(.whenReady)
        ticket.minimize()
        #expect(ticket.valid && ticket.readyIDs(automatic: true).isEmpty)
        #expect(try !String(decoding: JSONEncoder().encode(ticket), as: UTF8.self).contains("Unrelated closing words"))

        let longer = try tiktok(["desc": "📍 Fir Roasters | Midtown | Pine Harbor"])
        let full = SocialDeviceReader(load: { _ in longer }, host: host, inspect: { _ in .init(framesDecoded: 6) })
        let reading = try await full.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(Set(reading.findings.cafes.map(\.name)) == ["Alba Coffee", "Fir Roasters"])
        #expect(reading.stage == .video)
    }

    @Test func verifiedSupplementaryTextMustNeverClaimAMovieOrAllowAutomaticFiling() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let address = "📍 Green Table Coffee | North End | River City"
        for part in 0...2 {
            var clip = try tiktok(["desc": "Weekend tour", "video": ["duration": 23]])
            if part == 0 { clip.cover = URL(string: "https://p18-sign.tiktokcdn-us.com/card.jpg") }
            if part == 1 { clip.accessibilityText = address }
            if part == 2 { clip.subtitles = URL(string: movie) }
            let fixture = clip
            let reader = SocialDeviceReader(load: { _ in fixture }, subtitles: { _ in
                #expect(part == 2)
                return [.init(kind: .speech, position: 3, text: address)]
            }, cover: { _ in
                #expect(part == 0)
                return address
            }, inspect: { _ in
                Issue.record("An unavailable movie cannot be checked")
                return .init(framesDecoded: 6)
            })
            let outcome = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(outcome.stage == .details && outcome.findings.incomplete && outcome.signs.isEmpty)
            #expect(outcome.findings.cafes.map(\.name) == ["Green Table Coffee"])
            var ticket = SocialTicket(owner: "guest", source: source, findings: outcome.findings)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aCachedPreviewBelongsToOneShortLinkAndOneAccount() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let first = try #require(SocialPostLink(source))
        let other = try #require(SocialPostLink("https://www.tiktok.com/t/OtherPost"))
        let clip = try tiktok(["desc": syrup])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            Issue.record("A cached result was reused for another post")
            return .init(framesDecoded: 6)
        })
        let preview = try await reader.read(first, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(preview.stage == .caption)
        await #expect(throws: RecipeImportError.self) {
            try await reader.read(other, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test @MainActor func aVideoCanAddAnotherStopWhileTheFirstLookupIsSuspended() async {
        let first = SocialCafe(name: "North Roasters")
        let second = SocialCafe(name: "Rain Coffee")
        var rejected = SocialCafe(name: "Cove Coffee", city: "Westport")
        rejected.directoryChecked = true
        var current = [first, rejected]
        var delivered = [UUID]()
        await SocialMapLookup.lookupPending(current: { current }, search: { name in
            if name == first.name {
                await Task.yield()
                current.append(second)
            }
            return []
        }, receive: { stop, _ in delivered.append(stop.id); return true })
        #expect(delivered == [first.id, second.id])
    }

    @Test func aLongClipPreservesIndependentPositionsWithoutSilentlyDiscardingTheEnding() {
        let screen = (0..<192).map { SocialEvidence(kind: .frame, position: $0, text: "Chapter \($0)") }
        let voice = (0..<70).map { SocialEvidence(kind: .speech, position: $0 * 2, text: "Step \($0).") }
        let track = (0..<80).map { SocialEvidence(kind: .speech, position: $0 * 2, text: "Instruction \($0).") }
        let post = SocialPostEvidence(caption: "", media: screen + voice, cues: track)
        #expect(!post.truncated && post.blocks.count == screen.count + voice.count + track.count)
        #expect(post.blocks.contains { $0.text == "Instruction 79." && $0.position == 158 })
        let noisy = screen.map { SocialEvidence(kind: .frame, position: $0.position, text: $0.text + String(repeating: "x", count: 600)) }
        let full = SocialPostEvidence(caption: "", media: noisy, cues: track)
        #expect(full.truncated && full.blocks.reduce(0) { $0 + $1.text.utf8.count } <= RecipeReader.limit)
    }

    @Test @MainActor func aFlavorIsNotASecondBusinessAndAnExactIntroductionBeatsRepetition() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let post = try tiktok(["desc": "Our favorite coffee with rose syrup.", "poi": cityTag])
        let correct = cityShop
        let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { query in
            #expect(query == "Cafe Blue Finch, Pine Harbor")
            return [correct]
        }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 2, text: "Meet me at Cafe Blue Finch in Pine Harbor."),
                             .init(kind: .frame, position: 16, text: "Rose is my favorite flavor"),
                             .init(kind: .speech, position: 15, text: "Rose is my favorite flavor.")],
                  framesDecoded: 22)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.map(\.name) == ["Cafe Blue Finch"])
        #expect(result.findings.cafes.first?.taggedMatch == correct)
    }

    @Test @MainActor func aNoisySpokenNameNeedsAnIndependentExactLocalListing() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let post = try tiktok(["desc": "Our afternoon espresso.", "poi": cityTag])
        let good = SocialMapPlace(id: "c", name: "White Lantern", address: "13 Main St, Pine Harbor, ME",
                                  latitude: 44, longitude: -70, coffeeCategory: true)
        var elsewhere = good
        elsewhere.address = "22 Harbor Way, Other Town, NE"
        for (line, time, expected, listing) in [
            ("We visited white lantren for coffee.", 4, false, good),
            ("We visited white lantrn for coffee.", 4, true, good),
            ("We visited white lantrn for coffee.", 4, false, elsewhere),
            ("We visited white lantrn for coffee.", 60, false, good),
            ("This video is sponsored by White Lantern. Use my code for coffee.", 4, false, good)
        ] {
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in [listing] }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 5, text: "WHITE LANTERN"),
                                 .init(kind: .speech, position: time, text: line)],
                      framesDecoded: 24)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.map(\.name) == (expected ? [good.name] : []))
            #expect(result.findings.cafes.first?.chosen == nil)
        }
    }

    @Test @MainActor func aTourUsesShortTitlesAndSpeechInOrderWithAnExactLocalDirectoryCheck() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Favorite coffee shops on our walk.", "poi": cityTag])
        let names = ["Kindred Coffee Roasters", "Indigo Cup Coffee", "Lily at Rose's", "Bright Home",
                     "Polar Coffee", "Marigold", "The Orchard Hotel"]
        let frames = ["Kindred is always busy", "Indigo cup coffee.", "Lily at Rose’s", "bright home",
                      "Polar Coffee I think", "Marigold", "The Orchard Hotel", "USE MY CODE", "So cozy",
                      "Almost ready", "Overrated", "delightful", "Bright colors"]
        let spoken = ["Kind red is always busy.", "We went to indigo cup coffee.", "Then lily at roses.",
                      "I picked bright home.", "Poler Coffee for lunch.", "marigold", "The Orchard Hotel has a coffee bar.",
                      "This was sponsored by Cloudburst.", "So cozy.", "We're almost ready to eat.",
                      "I found the cake overrated.", "Everything was delightful.", "The bright colors were gorgeous."]
        let listings = names.enumerated().map { index, name in
            SocialMapPlace(id: "v\(index)", name: name, address: "\(index + 30) Main St, Pine Harbor, ME",
                           latitude: 44, longitude: -70, coffeeCategory: index != 6)
        }
        for local in [true, false] {
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(!query.lowercased().contains("sponsor") && !query.contains("CODE"))
                #expect(!query.recipeContains(#"\b(?:almost|overrated|delightful|colors)\b"#))
                var hits = listings
                if !local { for index in hits.indices { hits[index].address = "45 Main St, Twin Falls, ID" } }
                if query == "Kindred, Pine Harbor" { return [] }
                return hits
            }, inspect: { _ in
                var items = [SocialEvidence]()
                for (i, line) in frames.enumerated() {
                    items.append(.init(kind: .frame, position: 4 + 11*i, text: line))
                    items.append(.init(kind: .speech, position: 3 + 11*i, text: spoken[i]))
                }
                return .init(evidence: items, framesDecoded: 23)
            })
            let rows = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings.cafes
            if local {
                #expect(rows.map(\.name) == names)
                #expect(rows.allSatisfy { $0.choices.count == 1 && $0.chosen == nil })
                #expect(rows.last?.taggedMatch == nil)
            } else {
                #expect(rows.allSatisfy { $0.choices.isEmpty && $0.chosen == nil })
                #expect(!rows.contains { ["Kindred", "Lily at Rose's", "Marigold", "Bright Home"].contains($0.name) })
            }
        }
    }

    @Test func aDirectoryAliasRequiresAnExactLocalCoffeeListingAndManualConfirmation() {
        let title = SocialVenueTimeline.Candidate(name: "LUX Coffee", city: "Forest Park", second: 7,
                                                  supportedByAuthor: false, supportedBySign: true, introduced: false)
        let match = SocialMapPlace(id: "1", name: "LUX also known as Lantern House",
                                   address: "5 Pine Ave, Forest Park, IL", latitude: 41, longitude: -87, coffeeCategory: true)
        var elsewhere = match
        elsewhere.address = "17 Wide Way, Summer City, IL"
        var unrelated = match
        unrelated.name = "Luxurious aka The Lantern"
        var nearby = match
        nearby.name = "LUX and Co"
        let resolved = title.checked([nearby, elsewhere, unrelated, match])
        #expect(resolved?.choices == [match])
        #expect(resolved?.chosen == nil && resolved?.taggedMatch == nil && resolved?.requiresLocationConfirmation == true)
        #expect(title.checked([nearby, elsewhere, unrelated]) == nil)
    }

    @Test func aDistrictAndARepeatedPossessiveTownRemainSeparate() throws {
        let post = try tiktok(["desc": "Quiet Room is Woodbridge’s new lounge for espresso.", "poi": cityTag])
        let clues = SocialPostEvidence(caption: post.caption, media: [
            .init(kind: .speech, position: 1, text: "Our first time in Woodbridge."),
            .init(kind: .speech, position: 6, text: "Quiet Room is a lounge and coffee bar.")
        ], cues: [])
        let result = SocialVenueTimeline.candidates(post, clues)
        #expect(result.first?.clue.query == "Quiet Room, Pine Harbor, Woodbridge")
    }

    @Test func anUnfinishedMeasureMustNotSwallowTheNextInstruction() {
        let post = SocialPostEvidence(caption: "", media: [
            .init(kind: .speech, position: 6, text: "1 teaspoon"),
            .init(kind: .speech, position: 9, text: "Whisk until foamy.")
        ], cues: [.init(kind: .speech, position: 7, text: "almond extract")])
        #expect(post.blocks.filter { $0.channel == .spoken }.map(\.text) == ["1 teaspoon", "Whisk until foamy."])
        #expect(post.blocks.filter { $0.channel == .timed }.map(\.text) == ["almond extract"])
    }

    @Test func aShopCategorySuffixMayDifferOnlyAtTheVerifiedStreetAndCity() throws {
        let tag: Fields = ["name": "Dusk, Oak & Ember Coffee Shop", "ttTypeNameTiny": "Coffee Shop",
                           "address": "326 N Timber Rd, Mill Bay, OR 97402", "city": "Mill Bay"]
        var cafe = try #require(try tiktok(["poi": tag, "desc": "Morning coffee."]).taggedCafe)
        let expected = SocialMapPlace(id: "1", name: "Dusk, Oak & Ember", address: "326 N Timber Road, Mill Bay, OR",
                                      latitude: 44, longitude: -70, coffeeCategory: true)
        var wrongBranch = expected
        wrongBranch.address = "326 S Timber Rd, Mill Bay, OR"
        var wrongCategory = expected
        wrongCategory.coffeeCategory = false
        var wrongCity = expected
        wrongCity.address = "326 N Timber Road, Pine Bay, OR"
        var different = expected
        different.name += " Bakery"
        cafe.resolve([wrongBranch, wrongCategory, wrongCity, different, expected])
        #expect(cafe.choices == [expected])
        #expect(cafe.taggedMatch == expected && cafe.chosen == nil)
    }

    @Test @MainActor func aNeighborhoodAndNamedRestaurantCanUseTheCityTagWithoutSelectingABranch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "My morning espresso. Location: sunroom, north shore", "poi": cityTag])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 2) })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        let cafe = try #require(result.findings.cafes.first)
        #expect(cafe.query.placeWords == "sunroom north shore pine harbor")
        #expect(cafe.requiresLocationConfirmation == true && cafe.chosen == nil)
    }

    @Test @MainActor func aRepeatedDualUseVenueNeedsAnExactNameAndALocallySupportedCity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "Coffee at noon? Quiet Room is a local lounge in Woodbridge. Try the espresso."
        let clip = try tiktok(["desc": caption, "poi": cityTag])
        let right = SocialMapPlace(id: "right", name: "Quiet Room", address: "42 Hazel Way, Woodbridge, CT",
                                   latitude: 44, longitude: -70, coffeeCategory: false)
        var wrong = right
        wrong.address = "73 Hazel Way, Winchester, ME"
        var other = right
        other.name = "Quiet Room Two"
        let nearby = [wrong, other, right]
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in nearby }, inspect: { _ in
            .init(evidence: [.init(kind: .frame, position: 4, text: "Quiet Room"),
                             .init(kind: .speech, position: 4, text: "We’re visiting Quiet Room in Woodbridge for coffee.")],
                  framesDecoded: 3)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        let cafe = try #require(result.findings.cafes.first)
        #expect(cafe.choices == [right])
        #expect(cafe.chosen == nil && cafe.taggedMatch == nil && cafe.requiresLocationConfirmation == true)
    }

    @Test func accountChangesAndCancellationCannotReturnStaleResults() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        let other = "user." + UUID().uuidString
        let clip = try tiktok(["desc": syrup])
        let link = try #require(SocialPostLink(source))
        try inbox.activate("guest")
        let loading = SocialDeviceReader(load: { _ in try inbox.activate(other); return clip }, inspect: { _ in
            Issue.record("A stale account started a movie")
            return .init()
        })
        await #expect(throws: RecipeImportError.self) {
            try await loading.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        }
        try inbox.activate("guest")
        let processing = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
            try inbox.activate(other)
            return .init(framesDecoded: 3)
        })
        await #expect(throws: RecipeImportError.self) {
            try await processing.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        try inbox.activate("guest")
        let cancelled = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) {
            try await cancelled.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        #expect(try inbox.socialReport(owner: "guest").tickets.isEmpty)
    }

    @Test @MainActor func aTourRetainsExplicitMediaPinsAlongsideVerifiedStops() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        var post = try tiktok(["desc": "Coffee shops on our walk.", "poi": cityTag])
        post.accessibilityText = "📍 Mica House | South Bank | Pine Harbor"
        let clip = post
        let cafe = SocialMapPlace(id: "a", name: "Aster Coffee", address: "24 Lake Road, Pine Harbor, ME",
                                  latitude: 44, longitude: -70, coffeeCategory: true)
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
            query == "Aster Coffee, Pine Harbor" ? [cafe] : []
        }, inspect: { _ in
            .init(evidence: [
                .init(kind: .frame, position: 2, text: "Aster Coffee"),
                .init(kind: .speech, position: 3, text: "We visited Aster Coffee for espresso."),
                .init(kind: .frame, position: 12, text: "📍 Copper Reed | East Point | Pine Harbor\nOrder: the cortado"),
                .init(kind: .frame, position: 14, text: "📍 Copper Reed | East Point | Pine Harbor"),
                .init(kind: .frame, position: 22, text: "Sponsored by 📍 Cloud Radio | North Shore | Pine Harbor"),
                .init(kind: .frame, position: 29, text: "Scenery Coffee | Unknown Town")
            ], framesDecoded: 12)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        let rows = result.findings.cafes
        #expect(rows.map(\.name) == ["Mica House", "Aster Coffee", "Copper Reed"])
        #expect(rows.first?.area == "South Bank" && rows.last?.area == "East Point")
        #expect(rows.last?.tip == "Order: the cortado")
        #expect(rows.first { $0.name == cafe.name }?.choices == [cafe])
        #expect(rows.allSatisfy { $0.requiresLocationConfirmation == true && $0.chosen == nil })
    }

    @Test @MainActor func aTourRetainsEachExplicitBranchWithoutAssigningACityOnlyListing() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Our favorite coffee spots.", "poi": cityTag])
        let listing = SocialMapPlace(id: "b", name: "Pelican Coffee", address: "21 Elm Lane, Pine Harbor, ME",
                                     latitude: 44, longitude: -70, coffeeCategory: true, district: "Hill Park")
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in [listing] }, inspect: { _ in
            .init(evidence: [
                .init(kind: .frame, position: 1, text: "Pelican Coffee"),
                .init(kind: .speech, position: 2, text: "Our first stop is Pelican Coffee."),
                .init(kind: .frame, position: 4, text: "Location: Pelican Coffee | North End | Pine Harbor"),
                .init(kind: .frame, position: 13, text: "📍 Pelican Coffee | Old Port | Pine Harbor")
            ], framesDecoded: 10)
        })
        let rows = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings.cafes
        #expect(rows.map(\.area) == ["North End", "Old Port"])
        #expect(rows.allSatisfy { $0.name == listing.name && $0.city == "Pine Harbor" })
        #expect(rows.allSatisfy { $0.choices.isEmpty && $0.chosen == nil && $0.requiresLocationConfirmation == true })
    }

    @Test func aMixedUseVenueRejectsAConflictingKnownDistrict() throws {
        let clue = SocialVenueTimeline.Candidate(name: "Marble House", city: "River City", second: 1,
                                                 supportedByAuthor: true, supportedBySign: true, introduced: true,
                                                 mixedUse: true, district: "South Wharf")
        let wrong = SocialMapPlace(id: "w", name: clue.name, address: "15 Elm Way, River City, ME",
                                   latitude: 44, longitude: -70, coffeeCategory: false, district: "North Wharf")
        var right = wrong
        right.id = "r"
        right.district = "South Wharf"
        var unknown = wrong
        unknown.id = "u"
        unknown.district = nil
        let match = try #require(clue.checked([wrong, right, unknown]))
        #expect(match.choices == [right, unknown])
        #expect(match.chosen == nil && match.taggedMatch == nil)
        let rejected = try #require(clue.checked([wrong]))
        #expect(rejected.choices.isEmpty && !rejected.awaitsLookup)
        // An exact independently corroborated business can still be shown
        // with the neighborhood mismatch visible. Only the person can select it.
        #expect(rejected.differentDistrict == wrong && rejected.hasAddressToReview)
        #expect(rejected.taggedMatch == nil && rejected.chosen == nil)
        var saved = try JSONDecoder().decode(SocialCafe.self, from: JSONEncoder().encode(rejected))
        #expect(saved.differentDistrict == wrong && saved.choices.isEmpty)
        saved.choose(wrong)
        #expect(saved.differentDistrict == nil && saved.chosen == wrong && saved.confirmedManually)
        var duplicate = wrong
        duplicate.id = "extra"
        #expect(clue.checked([wrong, duplicate])?.differentDistrict == nil)
        #expect(match.differentDistrict == nil)
        var elsewhere = wrong
        elsewhere.address = "2 Oak Street, Cherry Cove, VT"
        #expect(clue.checked([elsewhere])?.differentDistrict == nil)
        let weak = SocialVenueTimeline.Candidate(name: clue.name, city: clue.city, second: 0, supportedByAuthor: false,
                     supportedBySign: false, introduced: true, mixedUse: true, district: clue.district)
        #expect(weak.checked([wrong])?.differentDistrict == nil)
    }

    @Test @MainActor func repeatedVisitQueriesShareOneResponseOnlyUntilTheNextRead() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Copper Tern Coffee"
        let caption = "We stopped by \(name) in Willowford."
        let listing = SocialMapPlace(id: "shop", name: name, address: "51 Finch Road, Willowford",
                                     latitude: 38, longitude: -79, coffeeCategory: true, locality: "Willowford")
        let elsewhere = SocialMapPlace(id: "away", name: name, address: "68 Peak Lane, Fernbridge",
                                       latitude: 38, longitude: -79, coffeeCategory: true, locality: "Fernbridge")
        for (url, post) in [(source, try tiktok(["desc": caption])),
                            (reel, try instagram(["caption": ["text": caption]]))] {
            let link = try #require(SocialPostLink(url))
            for outcome in ["offline", "empty", "elsewhere"] {
                var queries = [String]()
                let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { terms in
                    queries.append(terms)
                    if queries.count > 1 { return [listing] }
                    if outcome == "offline" { throw URLError(.timedOut) }
                    return outcome == "empty" ? [] : [elsewhere]
                }, inspect: { _ in .init(framesDecoded: 2) })
                let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(queries == ["\(name), Willowford"])
                if outcome == "elsewhere" {
                    #expect(first.findings.cafes.isEmpty)
                } else {
                    let clue = try #require(first.findings.cafes.first)
                    #expect(first.findings.cafes.count == 1 && clue.query == "\(name), Willowford")
                    #expect(clue.requiresLocationConfirmation == true && clue.choices.isEmpty && clue.chosen == nil)
                    #expect(clue.awaitsLookup == (outcome == "offline"))
                    #expect(first.findings.incomplete == (outcome == "offline"))
                }
                let retry = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(queries == Array(repeating: "\(name), Willowford", count: 2))
                #expect(retry.findings.cafes.first?.choices == [listing] && retry.findings.cafes.first?.chosen == nil)
            }
        }
    }

    @Test @MainActor func aFailedSearchCannotByItselfEstablishAVisit() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        for caption in ["We stopped by Copper Tern in Willowford.",
                        "My coffee mug is called Copper Tern Coffee in Willowford.",
                        "We skipped Copper Tern Coffee in Willowford.",
                        "We went to Copper Tern Coffee in Willowford and Fernbridge.",
                        "We visited Copper Tern Coffee in Willowford. Do not share my location."] {
            let item = try tiktok(["desc": caption])
            var queries = [String]()
            let reader = SocialDeviceReader(load: { _ in item }, searchVenue: {
                queries.append($0)
                throw URLError(.notConnectedToInternet)
            }, inspect: { _ in .init(framesDecoded: 2) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(queries.count == Set(queries).count)
            #expect(result.findings.cafes.isEmpty, "\(caption)")
        }
    }

    @Test @MainActor func aCaptionVisitCannotOverruleADisagreementInAnotherSourceWhenMapsFails() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let item = try tiktok(["desc": "We stopped at Copper Tern Coffee in Willowford."])
        for detail in ["We never visited Copper Tern Coffee in Willowford.", "We stopped at Copper Tern Coffee in Foxfield."] {
            for fromSender in [false, true] {
                let host = fromSender ? SocialHostEvidence(caption: detail, evidence: [], incomplete: false) : nil
                let samples = fromSender ? [] : [SocialEvidence(kind: .frame, position: 1, text: detail)]
                let reader = SocialDeviceReader(load: { _ in item }, host: host, searchVenue: { _ in
                    throw URLError(.timedOut)
                }, inspect: { _ in .init(evidence: samples, framesDecoded: 2) })
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(result.findings.cafes.isEmpty, "\(detail)")
            }
        }
    }

    @Test @MainActor func anEmptyDirectoryResponseIsDistinctFromAFailedTimelineRequest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Bay Lily has new coffee hours. Try the espresso.", "poi": cityTag])
        for offline in [true, false] {
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                if offline { throw URLError(.notConnectedToInternet) }
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 3, text: "BAY LILY"),
                                 .init(kind: .speech, position: 4, text: "Bay Lily makes a great cappuccino.")],
                      framesDecoded: 5)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let manual = try #require(result.findings.cafes.first)
            #expect(manual.name == "Bay Lily" && manual.choices.isEmpty && manual.chosen == nil)
            #expect(manual.awaitsLookup == offline)
        }
    }

    @Test func numberedAndBulletedLocalNamesNeedNoCityHeading() {
        let caption = """
        Stops on the coast
        1) Laurel Cafe • Cove City
        2. Lantern Roasters, Fort Fern
        📍 Nightjar Coffee • Little Bay
        3. Add coffee, Stir Well
        4. Glowing Coffee, Open Daily
        5. Jade Room, Pleasant Point
        """
        let names = SocialReader.read(source: source, caption: caption).cafes
        #expect(names.map(\.query) == ["Laurel Cafe, Cove City", "Lantern Roasters, Fort Fern", "Nightjar Coffee, Little Bay"])
        #expect(names.allSatisfy { $0.chosen == nil })
    }

    @Test @MainActor func namedVisitsUseTheAttachedTownFromSpeechOrTheShare() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Saturday by the sea."])
        let listing = SocialMapPlace(id: "one", name: "Chestnut Coffee", address: "4 Bay View, Upper Harbor",
                                     latitude: 40, longitude: -74, coffeeCategory: true)
        for fromHost in [true, false] {
            let offered = SocialHostEvidence(caption: "Bagels at Chestnut Coffee in Upper Harbor.\n#weekend",
                                             evidence: [], incomplete: false)
            let reader = SocialDeviceReader(load: { _ in clip }, host: fromHost ? offered : nil, searchVenue: { query in
                query == "Chestnut Coffee, Upper Harbor" ? [listing] : []
            }, inspect: { _ in
                .init(evidence: fromHost ? [] : [
                    .init(kind: .speech, position: 6, text: "That corner at Chestnut Coffee in Upper Harbor was packed by noon."),
                    .init(kind: .frame, position: 8, text: "chestnut coffee")
                ], framesDecoded: 10)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.map(\.name) == [listing.name])
            #expect(result.findings.cafes.first?.choices == [listing])
            #expect(result.findings.cafes.first?.chosen == nil)
        }
    }

    @Test @MainActor func aStopCardPairsOnlyWithItsOwnTownAndNeedsAnExactLocalShop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "A day on the river."])
        let list = [("Puffin Coffee", "Cape Vista"), ("Beryl Cafe", "Saint Arlo")]
        let places = list.map { name, town in
            SocialMapPlace(id: name, name: name, address: "4 Elm Ave, " + town, latitude: 43, longitude: -73, coffeeCategory: true)
        }
        var queries = [String]()
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
            queries.append(query)
            return places
        }, inspect: { _ in
            .init(evidence: [
                .init(kind: .frame, position: 2, text: "STOP 1\nPUFFIN COFFEE\nCAPE VISTA"),
                .init(kind: .frame, position: 10, text: "2.\nBeryl Cafe\nSaint Arlo"),
                .init(kind: .frame, position: 11, text: "Spot The Difference\nChime Coffee\nGold Port"),
                .init(kind: .frame, position: 13, text: "Stop Motion\nJasper Cafe\nLake City"),
                .init(kind: .frame, position: 20, text: "Stop 3\nSponsor Coffee\nOpen Daily"),
                .init(kind: .frame, position: 22, text: "Stop 4\nChime Coffee"),
                .init(kind: .frame, position: 24, text: "Gold Port"),
                .init(kind: .frame, position: 28, text: "Sponsored by\nSwift Cafe\nCape Vista")
            ], framesDecoded: 12)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(result.findings.cafes.map(\.name) == places.map(\.name))
        #expect(result.findings.cafes.map(\.choices) == places.map { [$0] })
        #expect(result.findings.cafes.allSatisfy { $0.chosen == nil })
        #expect(Set(queries.map(\.placeWords)) == ["puffin coffee cape vista", "beryl cafe saint arlo"])
    }

    @Test @MainActor func aSpokenListCanUseDifferentTownsAndOrdinalPunctuation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Our coffee crawl"])
        let places = [("Vesper Cafe", "Port Royal"), ("Sparrow Coffee", "Lake City")].map { name, town in
            SocialMapPlace(id: name, name: name, address: "8 Ash Road, " + town, latitude: 40, longitude: -74, coffeeCategory: true)
        }
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in places }, inspect: { _ in
            .init(evidence: [
                .init(kind: .speech, position: 2, text: "Our first stop: Vesper Cafe in Port Royal."),
                .init(kind: .speech, position: 17, text: "Next stop is Sparrow Coffee in Lake City."),
                .init(kind: .speech, position: 29, text: "A stop in the park for lunch.")
            ], framesDecoded: 15)
        })
        let rows = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings.cafes
        #expect(rows.map(\.name) == places.map(\.name))
        #expect(rows.map(\.choices) == places.map { [$0] })
        #expect(rows.allSatisfy { $0.chosen == nil })
    }

    @Test @MainActor func aSecondLocationNeedsIndependentEvidenceWhenTheCaptionAlreadyNamesOneShop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let stop = SocialMapPlace(id: "s", name: "Snowdrop Coffee", address: "1 East St, River City",
                                  latitude: 40, longitude: -74, coffeeCategory: true)
        for kind in ["pin", "tag", "incidental", "employment"] {
            let pin = kind == "pin"
            var fields: Fields = ["desc": pin ? "Breakfast at Snowdrop Coffee in River City." : "📍 Snowdrop Coffee, River City"]
            if !pin { fields["poi"] = taggedShop }
            let clip = try tiktok(fields)
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in [stop] }, inspect: { _ in
                let line: String
                switch kind {
                case "pin": line = "📍 Studio Orchard Cafe, River City"
                case "tag": line = "The next place is Studio Orchard Cafe in River City."
                case "employment": line = "My roommate worked at Studio Orchard Cafe in River City."
                default: line = "An ad for Studio Orchard Cafe."
                }
                return .init(evidence: [.init(kind: pin ? .frame : .speech, position: 16, text: line)], framesDecoded: 12)
            })
            let rows = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings.cafes
            let expected = pin || kind == "tag" ? [stop.name, "Studio Orchard Cafe"] : [stop.name]
            #expect(rows.map(\.name) == expected, "Unresolved second stop for \(kind)")
            #expect(rows.allSatisfy { $0.chosen == nil })
        }
    }

    @Test @MainActor func aTourUsesNamedStopsWithoutSendingAccountsOrLinksToMaps() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Our coffee crawl. Photos by @WeekendDiary", "poi": cityTag])
        let places = ["Saffron Coffee", "Ember Circle", "Green Heron Cafe"].map { name in
            SocialMapPlace(id: name, name: name, address: "6 Reed St, Pine Harbor", latitude: 40,
                           longitude: -70, coffeeCategory: true)
        }
        var queries = [String]()
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
            queries.append(query)
            return places
        }, inspect: { _ in
            .init(evidence: [
                .init(kind: .speech, position: 1, text: "My favorite is @CreatorName."),
                .init(kind: .frame, position: 3, text: "@Hidden Coffee"),
                .init(kind: .speech, position: 4, text: "My choice is ContactOnly@example.org"),
                .init(kind: .speech, position: 5, text: "My favorite is SomeDomain.example/PrivateTrail."),
                .init(kind: .speech, position: 6, text: "Next stop is #HashtagPlace"),
                .init(kind: .speech, position: 7, text: "Our pick is Personal_Photos."),
                .init(kind: .speech, position: 8, text: "We went to @Private.Middle."),
                .init(kind: .speech, position: 9, text: "Our favorite is ＠ProfileName"),
                .init(kind: .frame, position: 10, text: "Saffron Coffee\n@TourAccount"),
                .init(kind: .speech, position: 16, text: "https://example.org/photos. Our pick is Ember Circle."),
                .init(kind: .speech, position: 24, text: "Next stop is Green Heron Cafe. Thanks @CameraClub!")
            ], framesDecoded: 18)
        })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(Set(queries) == Set(places.map { $0.name + ", Pine Harbor" }))
        #expect(result.findings.cafes.map(\.name) == places.map(\.name))
    }

    @Test @MainActor func aTourExpandsOnlyCompletedLookupsWithoutApplicableResults() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let caption = "Today's stops #coffee"
        let city = "Pine Harbor"
        let title = "Maple Ridge"
        let tag: Fields = ["name": city, "category_name": "City"]
        let clips = [(try tiktok(["desc": caption, "poi": cityTag]), source),
                     (try instagram(["caption": ["text": caption], "location": tag]), reel)]
        let media = [SocialEvidence(kind: .speech, position: 2, text: "My pick is " + title + "."),
                     SocialEvidence(kind: .frame, position: 3, text: title)]
        let local = SocialMapPlace(id: "near", name: title + " Coffee", address: "8 Crane Road, " + city,
                                   latitude: 44, longitude: -70, coffeeCategory: true, locality: city)
        let distant = SocialMapPlace(id: "far", name: title, address: "7 Crane Road, Birch Water",
                                     latitude: 45, longitude: -69, coffeeCategory: true, locality: "Birch Water")
        for (clip, url) in clips {
            let link = try #require(SocialPostLink(url))
            let evidence = SocialPostEvidence(caption: caption, media: media, cues: [])
            let clue = try #require(SocialVenueTimeline.candidates(clip, evidence).first { $0.name == title })
            try #require(clue.canSearchCategory)
            let primary = title + ", " + city
            let expanded = local.name + ", " + city
            for first in [nil, [], [distant], [local]] as [[SocialMapPlace]?] {
                var calls = [String]()
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                    calls.append(query)
                    if query == expanded { return [local] }
                    guard let first else { throw URLError(.notConnectedToInternet) }
                    return first
                }, inspect: { _ in .init(evidence: media, framesDecoded: 4) })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let retry = first != nil && first != [local]
                #expect(calls == (retry ? [primary, expanded] : [primary]))
                #expect(read.findings.cafes.allSatisfy { $0.chosen == nil })
                let listings = read.findings.cafes.flatMap(\.choices)
                #expect(listings == (first == nil ? [] : [local]))
            }
        }
    }

    @Test func aCoffeeHashtagSuppliesContextForAnIndependentlyNamedStopOnly() throws {
        let clip = try tiktok(["desc": "Today's stops #coffee @TravelLog", "poi": cityTag])
        let cues = SocialPostEvidence(caption: clip.caption, media: [
            .init(kind: .speech, position: 2, text: "My pick is Maple Ridge."),
            .init(kind: .frame, position: 3, text: "Maple Ridge"),
            .init(kind: .speech, position: 8, text: "My favorite is #PrivateDiary.")
        ], cues: [])
        let stops = SocialVenueTimeline.candidates(clip, cues)
        #expect(stops.map(\.clue.query) == ["Maple Ridge, Pine Harbor"])
    }

    @Test @MainActor func venueCardsRetainOnlyTheirOwnAddressAndRequireAnExactLocalCafe() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let rows = [
            ("Copper Key Coffee\nLong Mill", "Copper Key Coffee", "", "", false),
            ("LONG MILL\nWaxwing Cafe", "Waxwing Cafe", "", "", false),
            ("Windward Roasters\nRiver Bend\nLong Mill", "Windward Roasters", "River Bend", "", false),
            ("Vendor Cafe\nRiver Bend, Long Mill", "Vendor Cafe", "River Bend", "", false),
            ("📍 Cedar Wood Coffee\nLong Mill, VT", "Cedar Wood Coffee", "", "", false),
            ("Canary Coffee Bar\n11 Birch Road, Long Mill", "Canary Coffee Bar", "", "11 Birch Road", false),
            ("📍 Spring Vale\n11 Birch Road", "Spring Vale", "", "11 Birch Road", true)
        ]
        for (card, name, district, street, tagged) in rows {
            var fields: Fields = ["desc": tagged ? "A morning at a coffee counter." : "Our afternoon away."]
            if tagged { fields["poi"] = ["name": "Long Mill", "ttTypeNameTiny": "City"] }
            let clip = try tiktok(fields)
            let right = SocialMapPlace(id: "match", name: name, address: "11 Birch Road, River Bend, Long Mill",
                                       latitude: 39, longitude: -75, coffeeCategory: true,
                                       locality: "Long Mill", district: "River Bend")
            var hotel = right
            hotel.id = "hotel"
            hotel.coffeeCategory = false
            var wrong = right
            wrong.id = "other"
            if !street.isEmpty {
                wrong.address = "111 Birch Road, River Bend, Long Mill"
            } else if !district.isEmpty {
                wrong.district = "Annex"
                wrong.address = "6 Grove St, Annex, Long Mill"
            } else {
                wrong.locality = "North Long Mill"
                wrong.address = "8 Long Mill Street, North Long Mill"
            }
            let directory = [hotel, wrong, right]
            var queries = [String]()
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: {
                queries.append($0)
                return directory
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 4, text: card)], framesDecoded: 8)
            })
            let found = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
            let query = [name, district, "Long Mill"].filter { !$0.isEmpty }.joined(separator: ", ")
            #expect(queries.map(\.placeWords) == [query.placeWords], "Bad card query for \(card)")
            #expect(found.cafes.map(\.choices) == [[right]], "Nonmatching or missing listing for \(card)")
            #expect(found.cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
        }
    }

    @Test func venueCardsKeepPinnedAddressLinesAndUnambiguousDistrictPunctuation() {
        for address in ["42 Maple Lane, Pine Falls", "42 Maple Lane\nPine Falls"] {
            let caption = "A quiet cafe before work.\n📍 Juniper & Pine\n" + address + "\nBest seats upstairs."
            let shops = SocialReader.read(source: source, caption: caption).cafes
            #expect(shops.map(\.query) == ["Juniper & Pine, 42 Maple Lane, Pine Falls"])
            #expect(shops.first?.requiresLocationConfirmation == true)
        }
        let shop = SocialReader.read(source: source, caption: "📍Meridian Cafe (Silver Grove, Pine Falls)").cafes
        #expect(shop.map(\.query) == ["Meridian Cafe, Silver Grove, Pine Falls"])
        #expect(shop.first?.area == "Silver Grove" && shop.first?.city == "Pine Falls")
    }

    @Test func venueCardsRejectContactDetailsMenusAndUnrelatedPersonalLocations() {
        for text in ["@Arbor Coffee\nPine Falls", "Shown by Lark Cafe\nRoyal Park", "Coffee Daily\n7 Thru 10",
                     "White Oak Cafe\nInstagram Stories", "Lark Cafe\nOpen Every Day", "Lark Cafe\nHome Office",
                     "Elk Coffee\nNew Arrivals", "Clay Cafe\nwww.short.example", "Contact: 55-018-1111\nArbor Coffee",
                     "📍Our House\n91 Maple Road, Pine Falls", "📍My Apartment\n114 Moss Ln, Pine Falls",
                     "📍Sponsor\nSend 23 To Enter, Pine Falls", "📍 Morning Coffee\n2 Cups Milk, Pine Falls"] {
            let frame = SocialEvidence(kind: .frame, position: 0, text: text)
            #expect(SocialCafeTag.locationClue(nil, caption: "A coffee outing.", evidence: [frame]) == nil, "\(text)")
            let places = SocialReader.read(source: source, caption: "A coffee outing.\n" + text).cafes
            #expect(!places.contains { $0.tag?.street.isEmpty == false }, "Forwarded private street in \(text)")
        }
    }

    @Test func namedShopIntroductionsRetainTheLocalityAndStopAtTheNextClause() {
        for words in ["Our guide took us to Driftwood Coffee in Oak Hills with a friend.",
                      "I tried Driftwood Coffee in Oak Hills this weekend.",
                      "We finally tried Driftwood Coffee in Oak Hills. Excellent service.",
                      "The sign reads Driftwood Coffee, Oak Hills.",
                      "We stopped at Driftwood Coffee in Oak Hills and ordered a pastry.",
                      "This is Driftwood Coffee in Oak Hills. 🪴",
                      "Coffee time at Driftwood Coffee in Oak Hills ☀️",
                      "In Oak Hills we visited Driftwood Coffee.",
                      "The place to get espresso in Oak Hills is Driftwood Coffee.",
                      "My go-to cafe in Oak Hills is still Driftwood Coffee and I love the terrace",
                      "Our favorite coffee shop in Oak Hills was Driftwood Coffee before we left."] {
            let sample = SocialEvidence(kind: .speech, position: 1, text: words)
            let place = SocialCafeTag.locationClue(nil, caption: "A day away.", evidence: [sample])
            #expect(place?.query == "Driftwood Coffee, Oak Hills", "\(words)")
            #expect(place?.requiresLocationConfirmation == true)
        }
        for words in ["My sponsor is Acorn Coffee in Fairtown.", "We went online to buy Acorn Coffee in Fairtown.",
                      "We tried making cold coffee in Fairtown.", "I tried Acorn Coffee in Fairtown with my discount code.",
                      "I tried a Cold Brew in Fairtown.", "We tried Acorn Coffee in our kitchen.",
                      "My family worked at Acorn Coffee in Fairtown.", "The sign reads @Acorn Coffee in Fairtown.",
                      "I added Acorn Coffee in this recipe.", "Use code ZOOM at Acorn Coffee in Fairtown.",
                      "A friend of mine called Acorn Coffee in Fairtown.", "A rumor about Acorn Coffee in Fairtown.",
                      "Contact our team at hello@AcornCoffee.com in Fairtown."] {
            let sample = SocialEvidence(kind: .speech, position: 0, text: words)
            #expect(SocialCafeTag.locationClue(nil, caption: "Shopping trip.", evidence: [sample]) == nil, "\(words)")
        }
    }

    @Test func plainlyNamedCountersWithoutPlaceTypesStayLocalUntilTheCityIsKnown() {
        for (kind, words) in [(SocialEvidence.Kind.frame, "This cafe is called Birch & Vale"),
                              (.speech, "The coffee bar is named Birch & Vale. The patio is behind the bar."),
                              (.slide, "Our coffee shop is called Birch & Vale!")] {
            let sample = SocialEvidence(kind: kind, position: 2, text: words)
            let place = SocialCafeTag.unlocatedShop(caption: "Saturday morning.", evidence: [sample])
            #expect(place?.name == "Birch & Vale", "\(words)")
            #expect(place?.city.isEmpty == true && place?.awaitsLookup == false)
            #expect(place?.requiresLocationConfirmation == true && place?.selectedID == nil)
        }
        let written = SocialCafeTag.unlocatedShop(caption: "The cafe is called Weather Glass.", evidence: [])
        #expect(written?.name == "Weather Glass")
        for caption in ["I had a coffee at Weather Glass.", "This cafe is named after our friend.",
                        "My drink from the cafe is called Weather Glass.",
                        "The pop-up I would open if I had a cafe is called Weather Glass.",
                        "The cafe is called @WeatherGlass.", "This cafe is called Weather Glass. #sponsored",
                        "My home cafe is called Weather Glass.", "If my cafe is called Weather Glass, can we go?",
                        "The cafe is called River Bell. This cafe is called Weather Glass."] {
            #expect(SocialCafeTag.unlocatedShop(caption: caption, evidence: []) == nil, "\(caption)")
        }
    }

    @Test func aDrinkAndATwoRowLocationCardKeepOnePinForEachActualBranch() throws {
        let ingredients = SocialEvidence(kind: .frame, position: 0, text: "Ginger Tea\n5 g ginger\n200 ml water\nSteep for 3 minutes.")
        let shop = "Hillside Cafe"
        let first = SocialEvidence(kind: .frame, position: 10, text: "📍 \(shop)\nBramblewick")
        let second = SocialEvidence(kind: .frame, position: 20, text: "📍 \(shop)\nNorth Coast")
        for cards in [[first], [first, second]] {
            let parsed = SocialReader.read(source: source, caption: "Morning tea and the afternoon cafe visits.",
                                           supplemental: [ingredients] + cards)
            #expect(parsed.recipes.count == 1)
            #expect(parsed.cafes.map(\.city) == Array(["Bramblewick", "North Coast"].prefix(cards.count)))
            #expect(parsed.cafes.allSatisfy { $0.requiresLocationConfirmation == true && $0.selectedID == nil })
        }
    }

    @Test func aPinnedBusinessAddressRetainsItsMeaningWhenTheCreatorChangesLineBreaks() throws {
        for separator in ["\n", ", ", " · ", " | "] {
            let text = "Today's cafe stop.\n📍 Cinder & Pearl" + separator + "27 Hawthorn Road, Seaton"
            let result = try #require(SocialCafeTag.captionAddress(text))
            #expect(result.query == "Cinder & Pearl, 27 Hawthorn Road, Seaton")
            #expect(result.requiresLocationConfirmation == true && result.selectedID == nil)
        }
        for text in ["A beautiful house.\n📍 Cinder & Pearl, 27 Hawthorn Road, Seaton",
                     "Coffee here.\n📍 My Home, 27 Hawthorn Road, Seaton",
                     "Coffee here.\n📍 Cinder & Pearl, 2 cups sugar, Seaton",
                     "Coffee here.\n📍 Cinder & Pearl, 27 Oak Street text 555-012-1234, Seaton",
                     "Coffee.\n📍 Cinder & Pearl, 27 Hawthorn Road, Seaton\n📍 Hazel Room"] {
            #expect(SocialCafeTag.captionAddress(text) == nil)
        }
    }

    @Test func aPersistentLowercaseSignNeedsASeparateNamedMentionAndAnExactListing() throws {
        let post = try tiktok(["desc": "A tour of my favorite coffee shops", "poi": cityTag])
        let signs: [SocialEvidence] = [
            .init(kind: .frame, position: 15, text: "A little further along\nbrocade"),
            .init(kind: .frame, position: 16, text: "Look at that window!\nbrocade")
        ]
        func read(_ samples: [SocialEvidence]) -> SocialVenueTimeline.Candidate? {
            let observations = SocialPostEvidence(caption: post.caption, media: samples, cues: [])
            return SocialVenueTimeline.candidates(post, observations).first { $0.name.placeWords == "brocade" }
        }
        let mention = SocialEvidence(kind: .frame, position: 18, text: "I especially loved Brocade on this trip")
        #expect(read(signs) == nil)
        #expect(read([signs[0], mention]) == nil)
        #expect(read(signs + [.init(kind: .frame, position: 80, text: mention.text)]) == nil)
        let shop = try #require(read(signs + [mention]))
        #expect(shop.exactListingOnly && !shop.canSearchCategory)
        #expect(shop.checked([]) == nil)
        #expect(shop.checked([cityShop]) == nil)
        var exact = cityShop
        exact.name = "Brocade"
        #expect(shop.checked([exact])?.name == exact.name)
    }

    @Test func individuallyNumberedShopsNeedNoNarratorButStillRequireExactDirectoryMatches() throws {
        let clip = try tiktok(["desc": "Our coffee crawl", "poi": cityTag])
        let input = ["01 · Salt Cove Cafe", "02. Coastline Roasters", "03 — Tin Roof Coffee",
                     "04. Free Delivery", "05. Personal@Inbox.net", "06. Open Daily"]
        let evidence = SocialPostEvidence(caption: clip.caption, media: input.enumerated().map {
            .init(kind: .frame, position: $0.offset * 6, text: $0.element)
        }, cues: [])
        let clues = SocialVenueTimeline.candidates(clip, evidence)
        #expect(clues.map(\.name) == ["Salt Cove Cafe", "Coastline Roasters", "Tin Roof Coffee"])
        #expect(clues.allSatisfy { $0.checked([]) == nil && $0.city == "Pine Harbor" })
    }

    @Test func attributedDrinksRequireAPlaceNameAndPreserveAStatedNeighborhood() {
        for phrase in ["The recipe from Compass Coffee in Upper West, Bayport.",
                       "The team at Compass Coffee in Upper West, Bayport showed me the steps.",
                       "A latte I ordered at Compass Coffee in Upper West, Bayport.",
                       "I got my order from Compass Coffee in Upper West, Bayport.",
                       "There was a coffee counter at Compass Coffee in Upper West, Bayport."] {
            let clue = SocialCafeTag.locationClue(nil, caption: "Tea with honey.", evidence: [
                .init(kind: .speech, position: 6, text: phrase)
            ], introductionOnly: true)
            #expect(clue?.query == "Compass Coffee, Upper West, Bayport", "\(phrase)")
            #expect(clue?.city == "Bayport" && clue?.area == "Upper West")
        }
        for phrase in ["Recipe from @BlueCoffee in Bayport.", "Recipe from My House in Bayport.",
                       "The recipe from Honey Milk in Bayport.", "Ordered from private@example.com in Bayport.",
                       "I ordered from their online shop in Bayport.", "Recipe from Vanilla Espresso in Bayport."] {
            #expect(SocialCafeTag.locationClue(nil, caption: phrase, evidence: []) == nil, "\(phrase)")
        }
    }

    @Test func explicitCoffeeWalksKeepEveryDestinationWithItsOwnTown() throws {
        let clip = try tiktok(["desc": "Our coffee walk yesterday"])
        let content = SocialPostEvidence(caption: clip.caption, media: [
            .init(kind: .frame, position: 1, text: "Orchard Espresso\nHarbor View"),
            .init(kind: .frame, position: 6, text: "📍Peony Roasters\nHarbor View"),
            .init(kind: .frame, position: 10, text: "📍Vesper Coffee Bar\nKennedy, Meadow City"),
            .init(kind: .frame, position: 12, text: "Iced Espresso\nMeadow City"),
            .init(kind: .frame, position: 13, text: "Almond Espresso\nMeadow City"),
            .init(kind: .frame, position: 21, text: "Town Coffee\nDRINK SPECIALS")
        ], cues: [])
        let stops = SocialVenueTimeline.candidates(clip, content)
        #expect(stops.map(\.clue.query) == ["Orchard Espresso, Harbor View", "Peony Roasters, Harbor View",
                                            "Vesper Coffee Bar, Kennedy, Meadow City"])
        #expect(stops.allSatisfy { $0.checked([]) == nil })
    }

    @Test func spokenJourneysWithMoreThanOneDestinationRemainLocallyBound() throws {
        let clip = try tiktok(["desc": "A day trip."])
        let content = SocialPostEvidence(caption: clip.caption, media: [], cues: [
            .init(kind: .speech, position: 1, text: "We had a coffee at Silk Cafe in Bayport."),
            .init(kind: .speech, position: 8, text: "When we arrived in Linden, we stopped at Riverbank Coffee."),
            .init(kind: .speech, position: 19, text: "We passed a freeway sign for Woodland in the afternoon.")
        ])
        #expect(SocialVenueTimeline.isTour(clip.caption, content))
        let stops = SocialVenueTimeline.candidates(clip, content)
        #expect(stops.map(\.clue.query) == ["Silk Cafe, Bayport", "Riverbank Coffee, Linden"])
        #expect(stops.allSatisfy { $0.checked([]) == nil })
    }

    @Test func keycapOrdinalsAreListMarkersButNeverIngredientQuantities() {
        let caption = "Cafe tour\n1️⃣ Cedar Cafe, Longview\n2️⃣ Blue Crane Coffee, Longview"
        let findings = SocialReader.read(source: source, caption: caption)
        #expect(findings.cafes.map(\.query) == ["Cedar Cafe, Longview", "Blue Crane Coffee, Longview"])
        #expect(findings.cafes.allSatisfy { $0.requiresLocationConfirmation == true })
        let recipe = SocialReader.read(source: source, caption: "1️⃣ Espresso\n2️⃣ Milk\n3️⃣ 20 ml maple syrup")
        #expect(recipe.cafes.isEmpty)
    }

    @Test func unlocatedShopNamesStayLocalAndCannotChooseOrRequestNearbyBranches() {
        for (caption, overlay) in [
            ("We stopped by Windward Coffee before our train left.", ""),
            ("I got this drink recipe from the team at Windward Coffee last year.", ""),
            ("The barista at Windward Coffee showed me the technique.", ""),
            ("Slow afternoon at the counter.", "WINDWARD COFFEE\nOpen until 3pm"),
            ("Our coffee stop along the coast.", "Windward Coffee")
        ] {
            let evidence = overlay.isEmpty ? [] : [SocialEvidence(kind: .frame, position: 3, text: overlay)]
            let shop = SocialCafeTag.unlocatedShop(caption: caption, evidence: evidence)
            #expect(shop?.name.placeWords == "windward coffee", "\(caption)")
            #expect(shop?.city.isEmpty == true && shop?.area.isEmpty == true && shop?.tag == nil)
            #expect(shop?.requiresLocationConfirmation == true && shop?.directoryChecked == true)
            #expect(shop?.awaitsLookup == false && shop?.chosen == nil && shop?.choices.isEmpty == true)
        }
        for caption in ["This video is sponsored by Plains Coffee.", "We visited @Private Coffee.",
                        "My friend called Plains Coffee.", "Another postcard from back home.",
                        "The barista at Plains Coffee and our friends at Sunset Cafe sent these.",
                        "I visited Plains Coffee in Oak Harbor.", "We stopped by Morning Coffee.", "I visited Simple House.",
                        "I ordered online from Brushwood Coffee.", "We made two shots of Espresso.",
                        "We stopped by High School Cafe.", "We visited the fictional Green Tree Cafe."] {
            #expect(SocialCafeTag.unlocatedShop(caption: caption, evidence: []) == nil, "\(caption)")
        }
        for overlay in ["Shaken Espresso", "Hot Coffee", "Brew Coffee", "Roasted Coffee", "Private Cafe",
                        "5 oz Vanilla Coffee", "Windward Coffee\n#sponsored", "Windward Coffee\nCoastline Cafe",
                        "Scenic Coffee\nStonegate", "Windward Coffee\nMeet us at 555-018-4532"] {
            let evidence = [SocialEvidence(kind: .frame, position: 0, text: overlay)]
            #expect(SocialCafeTag.unlocatedShop(caption: "Coffee from a day trip.", evidence: evidence) == nil,
                    "\(overlay)")
        }
    }

    @Test func shortLocalityIntroductionsStayInTheirOriginalChannel() {
        let title = SocialEvidence(kind: .frame, position: 2, text: "Stonegate, ME")
        let name = SocialEvidence(kind: .frame, position: 7, text: "Hearth Cafe\nOpen Wed-Sun")
        let arrived = SocialEvidence(kind: .speech, position: 12, text: "We just arrived in Stonegate.")
        let stop = SocialEvidence(kind: .speech, position: 16, text: "Our next stop is Hearth Cafe.")
        for records in [[title, name], [arrived, stop]] {
            let shop = SocialCafeTag.locationClue(nil, caption: "Day trip.", evidence: records)
            #expect(shop?.query == "Hearth Cafe, Stonegate")
            #expect(shop?.requiresLocationConfirmation == true)
        }
        let competing = SocialEvidence(kind: .frame, position: 6, text: "Fairport, NY")
        let farAway = SocialEvidence(kind: .speech, position: 80, text: stop.text)
        for records in [[title, stop], [arrived, name], [title, competing, name], [arrived, farAway],
                        [.init(kind: .frame, position: 1, text: "Stonegate"), name],
                        [.init(kind: .speech, position: 13, text: "I used to live in Stonegate."), stop]] {
            #expect(SocialCafeTag.locationClue(nil, caption: "", evidence: records) == nil)
        }
    }

    @Test func aPinAndItsDistrictNeverValidateAStreetInAConflictingTown() {
        let card = ["📍 Rapid River Coffee", "28 Forest Avenue", "The Quay, Lark Bay"]
        var shop = SocialCafeTag.addressCard(card, city: nil, coffeeContext: true)
        let other = SocialMapPlace(id: "wrong", name: "Rapid River Coffee",
                                 address: "28 Forest Avenue, The Quay, North Lark Bay",
                                 latitude: 37, longitude: -120, coffeeCategory: true,
                                 locality: "North Lark Bay", district: "The Quay")
        #expect(shop?.query == "Rapid River Coffee, 28 Forest Avenue, The Quay, Lark Bay")
        shop?.resolve([other])
        #expect(shop?.choices.isEmpty == true && shop?.taggedMatch == nil)
    }

    @Test func aRawStreetLineCannotBeAnOrderOrAContactEvenUnderATownTag() {
        let town = ["name": "North Ridge", "category_name": "City"]
        for blocked in ["2 cups steamed milk", "3 Private Road", "40 Birch Road Text Me",
                        "22 Last Lane 555 019 2020", "1 First Street in my apartment", "15 House Avenue, Call Us"] {
            let caption = "Coffee outing.\n📍 Hazel Room\n" + blocked
            #expect(SocialCafeTag.instagram(town, caption: caption) == nil, "\(blocked)")
            #expect(SocialCafeTag.captionAddress(caption + ", North Ridge") == nil)
        }
        let rows = ["Moon Rock Coffee", "28 Cedar Avenue, North Ridge"]
        #expect(SocialCafeTag.addressCard(rows, city: nil, coffeeContext: false)?.query ==
                "Moon Rock Coffee, 28 Cedar Avenue, North Ridge")
    }

    @Test func distinctLocalCardsAreAListEvenWithoutAnExplicitHeading() throws {
        let clip = try tiktok(["desc": "Just yesterday."])
        let cards = ["📍 Pinecone Cafe\nCloud Bay", "📍 Water Wheel Coffee\nCloud Bay"]
        let samples = cards.enumerated().map { i, text in SocialEvidence(kind: .frame, position: i * 10, text: text) }
        let observations = SocialPostEvidence(caption: clip.caption, media: samples, cues: [])
        #expect(SocialVenueTimeline.isTour(clip.caption, observations))
        #expect(SocialVenueTimeline.candidates(clip, observations).map(\.clue.query) ==
                ["Pinecone Cafe, Cloud Bay", "Water Wheel Coffee, Cloud Bay"])
        let repeated = SocialPostEvidence(caption: clip.caption, media: [samples[0], samples[0]], cues: [])
        #expect(!SocialVenueTimeline.isTour(clip.caption, repeated))
    }

    @Test func onlyAnExplicitPairedDistrictMayRefineATypedCity() {
        for words in ["We're in East Wharf in Longridge, visiting Garnet Cafe.",
                      "Garnet Cafe is here in East Wharf Longridge.",
                      "We're in Longridge in the East Wharf. This shop is called Garnet Cafe."] {
            let entry = SocialEvidence(kind: .speech, position: 1, text: words)
            let place = SocialCafeTag.locationClue("Longridge", caption: "Our coffee day.", evidence: [entry])
            #expect(place?.query == "Garnet Cafe, East Wharf, Longridge", "\(words)")
        }
        let otherTown = "We visited Garnet Cafe in Southbridge, not Longridge."
        #expect(SocialCafeTag.locationClue("Longridge", caption: otherTown, evidence: []) == nil)
    }

    @Test func distinctSignageAndDrinkAttributionStaySeparateFromPackaging() {
        let menu = "My cappuccino\n2 shots espresso\n4 oz oat milk\nSteam and pour over espresso."
        let brand = SocialEvidence(kind: .frame, position: 1, text: "AUTUMN COFFEE")
        #expect(SocialCafeTag.unlocatedShop(caption: menu, evidence: [brand]) == nil)
        for words in ["I was a barista at Crossroads Coffee in Brentford last year.",
                      "We had lunch at Crossroads Coffee in Brentford one spring.",
                      "The coffee shop we were at was called Crossroads Coffee in Brentford."] {
            let clue = SocialCafeTag.locationClue(nil, caption: words, evidence: [], introductionOnly: true)
            #expect(clue?.query == "Crossroads Coffee, Brentford", "\(words)")
        }
    }

    @Test func locationFirstHeadingsRequireAnExplicitGuideAndADistinctiveShopTitle() {
        for line in ["Lakeville coffee stop #3 | Farside Cafe",
                     "Lakeville Cafe Guide 8 • Farside Cafe",
                     "Lakeville coffee shops #27 — Farside Cafe",
                     "Lakeville cafe 5: Farside Cafe"] {
            let findings = SocialReader.read(source: source, caption: line)
            #expect(findings.cafes.map(\.query) == ["Farside Cafe, Lakeville"], "\(line)")
            #expect(findings.cafes.allSatisfy { $0.requiresLocationConfirmation == true })
        }
        for line in ["Discover coffee #4 | Buy Now", "My coffee #5 • Electric Kettle",
                     "Lakeville coffee #4 | Cedar Espresso Syrup", "@Town cafe #5 | Sunset Coffee",
                     "Lakeville cafe #ad | Summer House", "Coffee #2 • Sponsor Coffee"] {
            #expect(SocialReader.read(source: source, caption: line).cafes.isEmpty, "\(line)")
        }
    }

    @Test func incidentalBrandingOnATitleCardNeverBecomesAnUnlocatedVenue() {
        for line in ["Presented by\nCliffside Cafe\nLong Pond", "A partnership with\nCliffside Cafe",
                     "Subscribe Today\nCliffside Cafe\nMountain View", "Trip Notes\nCliffside Cafe\nLong Pond",
                     "Cliffside Cafe\nFree Shipping", "Cliffside Cafe\nOrder Now",
                     "Cliffside Cafe\n$14.95", "Cliffside Cafe\nPromo Event"] {
            let frame = SocialEvidence(kind: .frame, position: 4, text: line)
            #expect(SocialCafeTag.unlocatedShop(caption: "Coffee shop trip.", evidence: [frame]) == nil, "\(line)")
        }
    }

    @Test func unlocatedPinsAndCorroboratedNamesAwaitExplicitSearchAcrossATicketRoundTrip() throws {
        let pin = SocialReader.read(source: source, caption: "📍 Weathercock Coffee")
        let item = SocialVenueTimeline.Candidate(name: "Spire Coffee", city: "", second: 3,
                                                 supportedByAuthor: true, supportedBySign: true, introduced: true)
        let spoken = try #require(item.checked(nil))
        let pinned = try #require(pin.cafes.first)
        for place in [spoken, pinned] {
            #expect(place.city.isEmpty && !place.awaitsLookup && place.requiresLocationConfirmation == true)
            var ticket = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [place]))
            ticket.confirm(.whenReady)
            let data = try JSONEncoder().encode(ticket)
            var restored = try JSONDecoder().decode(SocialTicket.self, from: data)
            #expect(restored.valid && !restored.needsLookup && !restored.findings.cafes[0].awaitsLookup)
            #expect(restored.readyIDs(automatic: true).isEmpty)
            let branch = SocialMapPlace(id: "searched", name: place.name, address: "12 Center Lane, Cloverhill",
                                        latitude: 44, longitude: -74, coffeeCategory: true)
            restored.findings.cafes[0].choose(branch)
            #expect(restored.findings.cafes[0].chosen == branch && restored.findings.cafes[0].confirmedManually)
        }
        let tag = try #require(SocialCafeTag.instagram(["name": "Spire Coffee", "category_name": "Cafe"],
                                                     caption: "Nice day."))
        #expect(tag.cafe.tag != nil && tag.cafe.awaitsLookup)
    }

    @Test func aConflictingDirectoryDistrictOverridesAnIncidentalPostalName() throws {
        var shop = try #require(SocialCafeTag.addressCard(["Trellis Cafe", "North Shore, Kings Bay"],
                                                       city: nil, coffeeContext: false))
        let conflicting = SocialMapPlace(id: "wrong", name: shop.name, address: "123 West St, North Shore, Kings Bay",
                                        latitude: 41, longitude: -76, coffeeCategory: true,
                                        locality: "Kings Bay", district: "Upper West")
        shop.resolve([conflicting])
        #expect(shop.choices.isEmpty && shop.taggedMatch == nil)
    }

    @Test func numberedInternationalPinsKeepTheStreetDistrictAndTaggedCity() throws {
        let tag: Fields = ["name": "Lakewood", "category_name": "City"]
        for (spelling, normalized) in [
            ("Violet Grove, 32", "Violet Grove 32"), ("Camino del Sauce 28", "Camino del Sauce 28"),
            ("Linzerweg, 8b", "Linzerweg 8b"), ("Rua do Sol, 41", "Rua do Sol 41"),
            ("Via dei Fiori 75", "Via dei Fiori 75"), ("18 Ivy Terrace", "18 Ivy Terrace"),
            ("Naranjos, 12", "Naranjos 12")
        ] {
            let caption = "Our favorite place for coffee ☕\n📍Linen & Pine\n\(spelling), West Garden\nThe terrace is open."
            let post = try instagram(["caption": ["text": caption], "location": tag])
            guard var place = post.taggedCafe else {
                Issue.record("Missing international address \(spelling)")
                continue
            }
            #expect(place.query == "Linen & Pine, \(normalized), West Garden, Lakewood")
            let exact = SocialMapPlace(id: "exact", name: "Linen & Pine",
                                      address: normalized + ", West Garden, Lakewood", latitude: 38,
                                      longitude: -90, coffeeCategory: true, locality: "Lakewood", district: "West Garden")
            var different = exact
            different.id = "nearby"
            different.address = "121 West Garden Road, West Garden, Lakewood"
            place.resolve([different, exact])
            #expect(place.choices == [exact] && place.chosen == nil)
        }
        for blocked in ["My Apartment, 28", "Mobile, 8005550100", "Try This, 23", "Contact Us, 42",
                        "Order Now, 12", "Brown Sugar, 37", "example.org, 7", "Team@Mail, 89",
                        "Call Me, 43", "First Stop, 10", "Blue Room, 140, +1 555 333 4444"] {
            let caption = "Coffee stop.\n📍Rain Place\n\(blocked), Mint Hill"
            #expect(SocialCafeTag.instagram(tag, caption: caption) == nil, "Untrusted line \(blocked)")
        }
    }

    @Test func aTaggedTownAndItsNamedNeighborhoodRemainDistinctForReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let source = try #require(SocialPostLink(self.source))
        let tag: Fields = ["name": "Marigold Coffee", "ttTypeNameTiny": "Cafe", "city": "Northbridge"]
        let cases: [(String, String, String)] = [
            ("The nicest place for coffee in South Meadow this winter.", "", "South Meadow"),
            ("Une pause dans le quartier.", "On est à South Meadow pour un cappuccino.", "South Meadow"),
            ("Nuestro paseo en South Meadow, Northbridge", "", "South Meadow"),
            ("All the light comes in after lunch.", "We found a coffee shop in South Meadow.", "South Meadow"),
            ("My coffee in South Meadow. My dessert in Juniper Hill.", "", ""),
            ("My sister used to live in Pine Harbor.", "", ""),
            ("I bought coffee in @PrivateUser. Visit my profile.", "", ""),
            ("Coffee on the way to work.", "I grew up in White Hill.", "")
        ]
        for (caption, speech, area) in cases {
            let clip = try tiktok(["desc": caption, "poi": tag])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in [] }, inspect: { _ in
                .init(evidence: speech.isEmpty ? [] : [.init(kind: .speech, position: 4, text: speech)], framesDecoded: 4)
            })
            let final = try await reader.read(source, owner: "guest", inbox: inbox, finalOnly: true).findings
            #expect(final.cafes.map(\.area) == [area], "\(caption) \(speech)")
            #expect(final.cafes.map(\.city) == ["Northbridge"])
            #expect(final.cafes.first?.chosen == nil && final.cafes.first?.requiresLocationConfirmation == true)
        }
    }

    @Test func aDistrictSupportedByAnAddressRemainsBoundToThatStoreOnly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let tag: Fields = ["name": "Thistle", "city": "Hillcrest", "address": "7 South Lane", "ttTypeNameTiny": "Cafe"]
        for (label, area) in [
            ("📍Thistle, 7 South Lane, Eastbank, Hillcrest", "Eastbank"),
            ("Thistle\n📍7 South Lane, Eastbank, Hillcrest", "Eastbank"),
            ("Winding Stair, 7 South Lane, Eastbank, Hillcrest", ""),
            ("📍Thistle, 7 South Lane, Eastbank, Fair City", ""),
            ("📍Thistle, 17 South Lane, Eastbank, Hillcrest", "")
        ] {
            let clip = try tiktok(["desc": "At the coffee bar.\n" + label, "poi": tag])
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(evidence: [], framesDecoded: 3) })
            let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
            #expect(final.cafes.map(\.area) == [area], "\(label)")
            #expect(final.cafes.first?.tag?.street == "7 South Lane")
            #expect(final.cafes.first?.chosen == nil)
            if label.contains("Fair City") || label.contains("17 South Lane") {
                #expect(final.incomplete && final.cafes.first?.requiresLocationConfirmation == true)
                #expect(final.cafes.first?.city == "Hillcrest")
            }
        }
    }

    @Test func framedAndPrintedGuidesSupportBothOrdersOfTheStopAndItsArea() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let headings = ["Two coffee stops in Bay Grove", "A Bay Grove coffee tour this Saturday"]
        let directory = [("Bristle Coffee", "Willow Hill"), ("Stone Cafe", "Quarry")].map { name, area in
            SocialMapPlace(id: name, name: name, address: "28 Fir Street, " + area + ", Bay Grove",
                           latitude: 49, longitude: -112, coffeeCategory: true, locality: "Bay Grove", district: area)
        }
        for heading in headings {
            for frames in [true, false] {
                let rows = ["Willow Hill • Bristle Coffee", "Quarry • Stone Cafe"]
                let caption = frames ? heading : ([heading] + rows).joined(separator: "\n")
                let clip = try tiktok(["desc": caption])
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in directory }, inspect: { _ in
                    .init(evidence: frames ? rows.enumerated().map {
                        .init(kind: .frame, position: $0.offset * 12 + 3, text: $0.element)
                    } : [], framesDecoded: 8)
                })
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
                #expect(final.cafes.map(\.name) == directory.map(\.name), "\(heading), frames \(frames)")
                #expect(final.cafes.map(\.area) == ["Willow Hill", "Quarry"])
                #expect(final.cafes.allSatisfy { $0.city == "Bay Grove" && $0.chosen == nil &&
                    $0.requiresLocationConfirmation == true })
            }
        }
    }

    @Test func aSingleStoreTagStaysAuthoritativeWithoutInheritingOtherBranches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let label = "Robin House Cafe"
        let tag: Fields = ["name": label, "city": "Easthaven", "ttTypeNameTiny": "Cafe"]
        let branches = ["Canal Side", "Little Wharf"].map { area in
            SocialMapPlace(id: area, name: label, address: "4 Plum Lane, " + area + ", Easthaven",
                           latitude: 43, longitude: -72, coffeeCategory: true, locality: "Easthaven", district: area)
        }
        for caption in ["Each Robin House Cafe in Easthaven has a different theme.",
                        "Every Robin House Cafe in Easthaven has great cold brew."] {
            let clip = try tiktok(["desc": caption, "poi": tag])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in branches }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 3, text: "We had a cappuccino in Canal Side.")],
                      framesDecoded: 4)
            })
            let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
            #expect(final.cafes.map(\.name) == [label])
            var shop = try #require(final.cafes.first)
            #expect(shop.area == "Canal Side")
            shop.resolve(branches.reversed())
            #expect(shop.choices == [branches[0]])
            #expect(shop.selectedID == nil && shop.requiresLocationConfirmation == true)
        }
    }

    @Test func pinsFollowOnlyAnExplicitSharedRouteAndNeverChooseABranch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let names = ["Fuchsia Cafe", "Grain & Oak", "Robin Coffee"]
        for heading in ["Our Red Bay coffee walk from last summer", "Coffee breaks from my Red Bay trip"] {
            for areas in [false, true] {
                let pins = ["📍 Fuchsia Cafe", "📍 Grain & Oak", "📍 Robin Coffee"]
                let rows = areas ? zip(pins, ["North Sands", "West End", "First Hill"]).map { $0 + " • " + $1 } : pins
                let clip = try tiktok(["desc": ([heading] + rows).joined(separator: "\n")])
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in [] }, inspect: { _ in
                    .init(evidence: [], framesDecoded: 3)
                })
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
                #expect(final.cafes.map(\.name) == names)
                #expect(final.cafes.map(\.area) == (areas ? ["North Sands", "West End", "First Hill"] : ["", "", ""]))
                #expect(final.cafes.allSatisfy {
                    $0.city == "Red Bay" && $0.requiresLocationConfirmation == true && $0.selectedID == nil
                })
            }
        }
        for heading in ["Our Red Bay coffee tour in Deep Hollow", "We moved to Red Bay", "My brand sponsor in Red Bay"] {
            let caption = heading + "\n📍 Morning Light Cafe\n📍 Tender Fern"
            let result = SocialReader.read(source: source, caption: caption, supplemental: [])
            #expect(result.cafes.allSatisfy { $0.city.isEmpty && $0.directoryChecked == true })
        }
    }


    @Test func consecutiveTitleAndNeighborhoodCardsStayLocalToEachStop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let venues = [("Shale Cafe", "North Pier"), ("Nettle Coffee", "Lime Hill")]
        let catalog = venues.map { name, area in
            SocialMapPlace(id: name, name: name, address: "7 Mill Lane, " + area + ", White Sands",
                           latitude: 44, longitude: -73, coffeeCategory: true, locality: "White Sands", district: area)
        }
        for heading in ["Three hours in White Sands with two coffee stops", "Our White Sands coffee tour"] {
            for format in 0...2 {
                let post = try tiktok(["desc": heading])
                let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { query in
                    #expect(!query.contains("Guest") && !query.contains("example") && !query.contains("@"))
                    return catalog
                }, inspect: { _ in
                    let items = venues.enumerated().flatMap { index, item -> [SocialEvidence] in
                        let base = index * 17
                        switch format {
                        case 0:
                            return [.init(kind: .frame, position: base + 2, text: item.0),
                                    .init(kind: .frame, position: base + 6, text: item.1),
                                    .init(kind: .frame, position: base + 10, text: "our favorite pastry")]
                        case 1:
                            let lead = index == 0 ? "Our morning started at " : "The next stop was "
                            return [.init(kind: .speech, position: base + 2, text: lead + item.0 + " for cortados.")]
                        default:
                            return [.init(kind: .frame, position: base + 2, text: item.0),
                                    .init(kind: .frame, position: base + 6, text: index == 0 ? "Guest@example.net" : "Guest Account")]
                        }
                    }
                    return .init(evidence: items, framesDecoded: 11)
                })
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
                #expect(final.cafes.map(\.name) == catalog.map(\.name), "\(heading) \(format)")
                #expect(final.cafes.map(\.area) == (format == 0 ? ["North Pier", "Lime Hill"] : ["", ""]))
                #expect(final.cafes.allSatisfy { $0.city == "White Sands" && $0.requiresLocationConfirmation == true &&
                    $0.chosen == nil && $0.choices.count == 1 })
            }
        }
    }

    @Test func aNarratedStoreAlsoPrintedOnTheSignCanRemainPrivateWithNoCity() {
        let matching = [("Indian Summer", "The coffee spot is called Indian Summer and they roast on site."),
                        ("Blue Orchard", "We're at Blue Orchard for cappuccino."),
                        ("Timber Lane", "We had espresso at Timber Lane on Tuesday.")]
        for (name, text) in matching {
            let evidence = [SocialEvidence(kind: .frame, position: 2, text: name),
                            SocialEvidence(kind: .speech, position: 4, text: text)]
            let item = SocialCafeTag.unlocatedShop(caption: "A rainy day.", evidence: evidence)
            #expect(item?.name == name, "\(name)")
            #expect(item?.city == "" && item?.tag == nil && item?.requiresLocationConfirmation == true)
            #expect(item?.awaitsLookup == false)
        }
        for (name, text) in [("My Sister", "I met my sister at the coffee shop."),
                             ("Ocean Place", "This coffee video is sponsored by the team at Ocean Place."),
                             ("Golden Spoon", "Buy the coffee scoop at Golden Spoon for $10."),
                             ("Winter Lane", "I sat down at Winter Lane School for coffee."),
                             ("Silver Sands", "My friend called Silver Sands to check the coffee price."),
                             ("Brown Butter", "I added my coffee at Brown Butter stage."),
                             ("North Court", "I got coffee at @North Court."),
                             ("Creamy Vanilla", "My coffee was called Creamy Vanilla.") ] {
            let evidence = [SocialEvidence(kind: .frame, position: 2, text: name),
                            SocialEvidence(kind: .speech, position: 4, text: text)]
            #expect(SocialCafeTag.unlocatedShop(caption: "", evidence: evidence) == nil, "\(name)")
        }
    }


    @Test func localityClausesStopAtProseAndPreserveAPossessiveOrCompoundTown() throws {
        for (line, area) in [
            ("The barista at Sable Coffee in Clear Water recommended it to us.", ""),
            ("Outside Sable Coffee in Holly Grove, Clear Water. People waiting for coffee.", "Holly Grove"),
            ("Our cortado at Sable Coffee in Clear Water’s Holly Grove was the highlight.", "Holly Grove"),
            ("We went to Sable Coffee in Clear Water's Holly Grove for breakfast.", "Holly Grove"),
            ("A drink at Sable Coffee in Clear Water changed my mind.", "")
        ] {
            let place = try #require(SocialCafeTag.locationClue(nil, caption: line, evidence: [], introductionOnly: true), "\(line)")
            #expect(place.name == "Sable Coffee" && place.city == "Clear Water" && place.area == area, "\(line)")
            #expect(place.tag?.cityOnly == true && place.selectedID == nil && place.requiresLocationConfirmation == true)
        }
        for line in ["I was working at the office in Water last year.",
                     "The barista at Sable Coffee in our family home was a friend.",
                     "An ad sponsored by Sable Coffee in Clear Water was in the mail.",
                     "Outside @Sable Coffee in Clear Water. Visit our profile.",
                     "I looked at Sable Coffee in my online cart.",
                     "Cups at Sable Coffee in my kitchen changed color."] {
            #expect(SocialCafeTag.locationClue(nil, caption: line, evidence: [], introductionOnly: true) == nil, "\(line)")
        }
    }

    @Test func aCoffeeRouteCanBeIdentifiedByIndividualStopIntroductions() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let venues = [("Magnolia Cafe", "Crow Beach"), ("Lupine Coffee", "Linden")]
        let catalog = venues.map { name, area in
            SocialMapPlace(id: name, name: name, address: "37 Western Road, " + area + ", Mornington",
                           latitude: 45, longitude: -74, coffeeCategory: true, locality: "Mornington", district: area)
        }
        for format in 0...2 {
            let headings = ["Breakfast in Mornington, followed by coffee.",
                            "Where to find coffee in Mornington by district",
                            "Two of my favorites in Mornington this winter"]
            let post = try tiktok(["desc": headings[format]])
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in catalog }, inspect: { _ in
                let items = venues.enumerated().flatMap { index, item -> [SocialEvidence] in
                    let base = index * 19
                    switch format {
                    case 0:
                        let lead = index == 0 ? "We started at " : "Our second stop was "
                        return [.init(kind: .speech, position: base + 1, text: lead + item.0 + " for breakfast.")]
                    case 1:
                        return [.init(kind: .frame, position: base + 2, text: item.1 + " · " + item.0)]
                    default:
                        return [.init(kind: .frame, position: base + 1, text: item.0),
                                .init(kind: .frame, position: base + 4, text: item.1)]
                    }
                }
                return .init(evidence: items, framesDecoded: 11)
            })
            let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
            #expect(final.cafes.map(\.name) == catalog.map(\.name), "\(format)")
            #expect(final.cafes.map(\.area) == (format == 0 ? ["", ""] : ["Crow Beach", "Linden"]), "\(format)")
            #expect(final.cafes.allSatisfy { $0.city == "Mornington" && $0.requiresLocationConfirmation == true &&
                $0.chosen == nil && $0.choices.count == 1 })
        }
    }


    @Test func anIndependentlyNamedShopCanUseAnAreaFromAnotherSource() {
        let caption = "Coffee break in Pine Valley with my sister."
        for (display, spoken, expected) in [
            ("Bramble Cafe", "We had Bramble Cafe to ourselves.", "Bramble Cafe"),
            ("A window seat at Strand Coffee with a hot drink.", "My favorite spot was Strand Coffee.", "Strand Coffee"),
            ("", "The spot we visited was Lake Espresso.", "Lake Espresso")
        ] {
            let blocks = [SocialEvidence(kind: .frame, position: 0, text: display),
                          SocialEvidence(kind: .speech, position: 9, text: spoken)]
            let candidate = SocialCafeTag.locationClue(nil, caption: caption, evidence: blocks)
            #expect(candidate?.name == expected && candidate?.city == "Pine Valley", "\(expected)")
            #expect(candidate?.tag?.cityOnly == true && candidate?.requiresLocationConfirmation == true)
        }
        for (display, spoken) in [("My Friend", "We had My Friend to ourselves."),
                                  ("Bramble Cafe", "Ad sponsored by Bramble Cafe."),
                                  ("Rainy Cafe", "A quiet morning tomorrow at school."),
                                  ("At @Rainy Cafe", "This was @Rainy Cafe in her profile." ),
                                  ("New Cafe", "Our thoughts on New Cafe."),
                                  ("Plum Cafe", "We love Plum Cafe and Moss Cafe.")] {
            let evidence = [SocialEvidence(kind: .frame, position: 0, text: display),
                            SocialEvidence(kind: .speech, position: 7, text: spoken)]
            #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: evidence,
                                                introductionOnly: true) == nil, "\(display)")
        }
    }

    @Test func locationDetailsMustIdentifyTheSameNamedStoreAndSameNumber() throws {
        let linked = [SocialEvidence(kind: .speech, position: 2, text: "We stopped by Thistle Coffee in Cape Arbor."),
                      SocialEvidence(kind: .speech, position: 5, text: "They are at 73 Reed Terrace and there is a patio.")]
        let store = try #require(SocialCafeTag.locationClue(nil, caption: "", evidence: linked))
        #expect(store.query == "Thistle Coffee, 73 Reed Terrace, Cape Arbor")
        for line in ["Our apartment is at 73 Reed Terrace.", "My mom is at 73 Reed Terrace.",
                     "We bought a new phone at 99 dollars.", "Call 555123456 for the hours.",
                     "The kitchen is at 300 Degrees.", "Meet me at 73 Reed Terrace.", "At 7 AM."] {
            let place = SocialCafeTag.locationClue(nil, caption: "", evidence: [
                linked[0], .init(kind: .speech, position: 5, text: line)
            ])
            #expect(place?.tag?.street == "", "\(line)")
        }
        var candidate = SocialCafe(name: "Sparrow Coffee", city: "Middlebrook")
        candidate.tag = .init(street: "Rua da Serra 12a", district: "", alternateName: nil, cityOnly: true)
        let options = ["12A Rua da Serra", "12 Rua da Serra", "Rua da Serra 120", "West Rua da Serra 12A",
                       "Rua da Serra 12A Unit B"].map {
            SocialMapPlace(id: $0, name: candidate.name, address: $0 + ", Middlebrook", latitude: 41,
                           longitude: -73, coffeeCategory: true, locality: "Middlebrook")
        }
        candidate.resolve(options)
        #expect(candidate.choices == [options[0]] && candidate.selectedID == nil)
        #expect(SocialCafeTag.printedTown("Xi’an") == "Xi’an")
    }


    @Test func descriptiveRouteHeadingsCannotDisplaceAnExplicitTown() {
        for title in ["Top coffee shops worth the trip", "Favourite coffee guide", "Popular coffee spots",
                      "A Few coffee stops today", "Our Favourite coffee walk", "Weekly coffee list",
                      "Good coffee shops here", "Best Local coffee spots", "Early morning coffee spots"] {
            let row = SocialEvidence(kind: .frame, position: 2, text: "Location: Sage & Salt | Brooklyn Hill")
            let result = SocialReader.read(source: source, caption: title, supplemental: [row])
            #expect(result.cafes.map(\.query) == ["Sage & Salt, Brooklyn Hill"], "\(title)")
            #expect(SocialVenueTimeline.sharedTown(title) == nil, "\(title)")
        }
    }


    @Test func aDistrictAndItsParentCityNeedExplicitIndependentEvidence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let name = "Slate Cafe"
        let listings = ["Walnut Park", "Centre Square"].map { area in
            SocialMapPlace(id: area, name: name, address: "5 Rose Way, " + area + ", Long Valley",
                           latitude: 48, longitude: -84, coffeeCategory: true, locality: "Long Valley", district: area)
        }
        for caption in ["New coffee near the park in Long Valley.", "Another day outside."] {
            let post = try tiktok(["desc": caption])
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in listings }, inspect: { _ in
                .init(evidence: [.init(kind: .speech, position: 0, text: "Our favorite coffee spot around Walnut Park is Slate Cafe.")],
                      framesDecoded: 8)
            })
            let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let cafe = try #require(read.findings.cafes.first)
            #expect(cafe.name == name && cafe.selectedID == nil && cafe.requiresLocationConfirmation == true)
            if caption.contains("Long Valley") {
                #expect(cafe.city == "Long Valley" && cafe.area == "Walnut Park")
            } else {
                #expect(cafe.city == "Walnut Park" && cafe.area.isEmpty)
            }
        }
    }

    @Test func stopCardsCanBeMoreSpecificThanTheRouteTitleButNotATypedCity() throws {
        let controls: Fields = ["ttTypeNameTiny": "City", "name": "Portvale", "city": "Portvale"]
        let names = ["Aster Coffee", "Cedar Cafe"]
        let towns = ["Hillport", "Briar Glen"]
        let caption = "The Wind Coast coffee guide"
        let evidence = SocialPostEvidence(caption: caption, media: [
            .init(kind: .frame, position: 1, text: towns[0] + "\n" + names[0]),
            .init(kind: .frame, position: 2, text: towns[1] + "\n" + names[1])
        ], cues: [])
        let places = names.indices.map { index in
            SocialMapPlace(id: names[index], name: names[index], address: "52 Water Lane, " + towns[index],
                           latitude: 44, longitude: -73, coffeeCategory: true, locality: towns[index])
        }
        for tagged in [false, true] {
            var data: Fields = ["desc": caption]
            if tagged { data["poi"] = controls }
            let post = try tiktok(data)
            let clues = SocialVenueTimeline.candidates(post, evidence)
            let matches = clues.compactMap { $0.checked(places) }
            if tagged {
                #expect(matches.isEmpty)
            } else {
                #expect(matches.map(\.name) == names)
                #expect(matches.map(\.city) == towns)
                #expect(matches.allSatisfy { $0.selectedID == nil && $0.requiresLocationConfirmation == true })
            }
        }
    }


    @Test func pairedLocationTitlesRequireTheNarratorToIntroduceTheSameShop() throws {
        let caption = "Coffee and lunch in Orchard hill."
        let post = try tiktok(["desc": caption])
        let title = SocialEvidence(kind: .frame, position: 5, text: "Copper Veil")
        let location = SocialEvidence(kind: .frame, position: 8, text: "Orchard Hill, Rose Bay")
        let local = SocialMapPlace(id: "1", name: title.text, address: "16 Pier Street, Orchard Hill, Rose Bay",
                                  latitude: 41, longitude: -79, coffeeCategory: true, locality: "Rose Bay", district: "Orchard Hill")
        var wrong = local
        wrong.id = "2"
        wrong.district = "Willow Bluff"
        for (spoken, time, trusted) in [
            ("The cappuccino at Copper Veil was incredible.", 4, true),
            ("Nous sommes chez Copper Veil pour un espresso.", 6, true),
            ("The cappuccino at Copper Veil was incredible.", 32, false),
            ("This coffee is sponsored by the team at Copper Veil.", 4, false),
            ("The barista at Other Coffee was kind.", 5, false),
            ("I was wearing my Copper Veil jacket.", 2, false),
            ("Coffee with @Copper Veil.", 3, false)
        ] {
            let audio = SocialEvidence(kind: .speech, position: time, text: spoken)
            let summary = SocialPostEvidence(caption: caption, media: [title, location, audio], cues: [])
            let choices = SocialVenueTimeline.candidates(post, summary).compactMap { $0.checked([local, wrong]) }
            if trusted {
                let stop = try #require(choices.first, "\(spoken)")
                #expect(stop.name == title.text && stop.city == "Rose Bay" && stop.area == "Orchard Hill")
                #expect(stop.choices == [local] && stop.selectedID == nil && stop.requiresLocationConfirmation == true)
            } else {
                #expect(choices.isEmpty, "\(spoken)")
            }
        }
    }

    @Test func aDescriptorAfterTheNameStillNeedsAnExactDirectoryResult() throws {
        for caption in ["We had the latte at Orchard Lace, a coffee shop in Palm Park, Cedar Point.",
                        "Mi desayuno en Orchard Lace, una cafeteria de Palm Park en Cedar Point.",
                        "On arrive chez Orchard Lace, un cafe de Palm Park à Cedar Point."] {
            var place = try #require(SocialCafeTag.locationClue(nil, caption: caption, evidence: [], introductionOnly: true),
                                     "\(caption)")
            #expect(place.query == "Orchard Lace, Palm Park, Cedar Point")
            let market = SocialMapPlace(id: "1", name: place.name, address: "3 Oak St, Palm Park, Cedar Point",
                                        latitude: 44, longitude: -75, coffeeCategory: false, locality: "Cedar Point", district: "Palm Park")
            var cafe = market
            cafe.id = "2"
            cafe.coffeeCategory = true
            place.resolve([market, cafe])
            #expect(place.choices == [cafe] && place.selectedID == nil && place.requiresLocationConfirmation == true)
        }
        for caption in ["We met at High School, a cafe in Southbank, Bay Port.",
                        "Visit @Orchard Lace, a coffee shop in Palm Park, Cedar Point.",
                        "Sponsored by the team at Orchard Lace, a cafe in Palm Park, Cedar Point.",
                        "Mi pedido en mi casa, una cafeteria de siempre en Pueblo."] {
            #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: [], introductionOnly: true) == nil)
        }
    }


    @Test func oneShopSignDuringAPersonalVisitRequiresAnExactLocalDirectoryMatch() throws {
        let visit = "My version of the iced latte we tried in Stone Bridge."
        let label = SocialEvidence(kind: .frame, position: 3, text: "Horizon Cafe")
        let recipe = SocialEvidence(kind: .frame, position: 10, text: "Honey latte\n1 tbsp honey\nStir it in.")
        var candidate = try #require(SocialCafeTag.locationClue("Elm Harbor", caption: visit,
                                                                evidence: [label, recipe], introductionOnly: true))
        #expect(candidate.query == "Horizon Cafe, Stone Bridge, Elm Harbor")
        let other = SocialCafeTag.locationClue("Elm Harbor", caption: "We ordered an iced cappuccino around Stone Bridge.",
                                               evidence: [label], introductionOnly: true)
        #expect(other?.query == candidate.query)
        let cafe = SocialMapPlace(id: "target", name: "Horizon Cafe", address: "6 Hill Lane, Stone Bridge, Elm Harbor",
                                   latitude: 41, longitude: -74, coffeeCategory: true, locality: "Elm Harbor", district: "Stone Bridge")
        var wrong = cafe
        wrong.id = "other"
        wrong.district = "Green Side"
        candidate.resolve([wrong, cafe])
        #expect(candidate.choices == [cafe] && candidate.requiresLocationConfirmation == true && candidate.chosen == nil)
        let another = SocialEvidence(kind: .frame, position: 9, text: "Quartz Cafe")
        for (caption, evidence) in [
            ("My recipe for coffee in Stone Bridge.", [label]),
            ("We bought a laptop in Stone Bridge.", [label]),
            ("A drink sponsored by Horizon Cafe that we tried in Stone Bridge.", [label]),
            (visit, [label, another]), (visit, [.init(kind: .frame, position: 2, text: "Hazelnut Coffee")]),
            (visit, [.init(kind: .frame, position: 2, text: "@Horizon Cafe")]),
            (visit, [.init(kind: .frame, position: 2, text: "Private Cafe")]),
            ("We had lunch in Stone Bridge. Dinner in East Town.", [label])
        ] {
            #expect(SocialCafeTag.locationClue("Elm Harbor", caption: caption, evidence: evidence,
                                                introductionOnly: true) == nil, "\(caption)")
        }
    }


    @Test func aVerifiedAreaCanGainItsStreetWithoutInheritingADifferentAddress() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let typed: Fields = ["name": "Silver Bay", "ttTypeNameTiny": "City", "city": "Silver Bay"]
        let post = try tiktok(["desc": "An early cortado before lunch.", "poi": typed])
        let shop = "Field Notes Cafe"
        let branch = SocialMapPlace(id: "address", name: shop, address: "22 Coral Lane, Downhill, Silver Bay",
                                    latitude: 47, longitude: -74, coffeeCategory: true, locality: "Silver Bay", district: "Downhill")
        for (title, location, when, expected) in [(shop, "22 Coral Ln", 7, "22 Coral Ln"),
                                                 (shop, "21 Coral Lane", 7, ""),
                                                 (shop, "22 Coral Lane", 36, ""),
                                                 ("Other Cafe", "22 Coral Lane", 7, ""),
                                                 (shop, "22 Private Home", 7, ""),
                                                 (shop, "Contact 5551237766", 7, "")] {
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in [branch] }, inspect: { _ in
                .init(evidence: [
                    .init(kind: .speech, position: 2, text: "We stopped by Field Notes Cafe in Downhill, Silver Bay."),
                    .init(kind: .frame, position: 4, text: title),
                    .init(kind: .frame, position: when, text: location)
                ], framesDecoded: 8)
            })
            let set = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let verified = try #require(set.findings.cafes.first)
            #expect(verified.name == shop && verified.city == "Silver Bay" && verified.area == "Downhill")
            #expect(verified.tag?.street == expected, "\(title), \(location), \(when)")
            #expect(verified.choices == [branch] && verified.chosen == nil)
        }
    }


    @Test func aPrintedTradeNameRepeatedIndependentlyCanStayForManualReviewDuringATour() throws {
        let post = try tiktok(["desc": "Our favorite coffee shops this season", "poi": cityTag])
        let name = "Amber Sparrow at Burlow’s"
        let correct = SocialMapPlace(id: "sign", name: name, address: "10 Bay Road, Pine Harbor, ME",
                                     latitude: 45, longitude: -72, coffeeCategory: true)
        for (title, voice, time, keep) in [
            (name, "Amber Sparrow at Burlow's opened just after sunrise.", 10, true),
            (name, "We like how Amber Sparrow at Burlow's looks in the morning.", 13, true),
            (name, "We passed Amber Sparrow and the window at Burlow’s.", 10, false),
            (name, "Amber Sparrow at Burlow's opened early.", 29, false),
            (name, "Sponsored by Amber Sparrow at Burlow’s.", 12, false),
            ("Breakfast at Burlow’s", "Breakfast at Burlow’s was delicious.", 12, false),
            ("Friends at Sally’s", "Friends at Sally's made the coffee.", 12, false),
            ("My Morning at Casey’s", "My morning at Casey’s home.", 12, false),
            ("Sleep at Auntie’s", "Sleep at Auntie's was wonderful.", 12, false),
            ("Part Two", "Part two is out tomorrow.", 12, false)
        ] {
            let video = SocialPostEvidence(caption: post.caption, media: [.init(kind: .frame, position: 12, text: title)],
                                           cues: [.init(kind: .speech, position: time, text: voice)])
            let rows = SocialVenueTimeline.candidates(post, video)
            let options = rows.compactMap { $0.checked([]) }
            if keep {
                let kept = try #require(options.first)
                #expect(kept.name.placeWords == name.placeWords && kept.city == "Pine Harbor")
                #expect(kept.directoryChecked == true && kept.requiresLocationConfirmation == true && kept.choices.isEmpty)
                #expect(rows.compactMap { $0.checked([correct]) }.first?.choices == [correct])
                var wrong = correct
                wrong.address = "8 Second Road, North Mason"
                #expect(rows.compactMap { $0.checked([wrong]) }.isEmpty)
                wrong.address = correct.address
                wrong.coffeeCategory = false
                #expect(rows.compactMap { $0.checked([wrong]) }.isEmpty)
            } else {
                #expect(options.isEmpty, "\(title), \(time)")
            }
        }
    }

    @Test func orderedCardsRespectBothTheCityHeadingAndEachLocalLabel() throws {
        let city = "Oak Bay"
        let labels = ["Paper Rose Coffee", "Willow & Stone", "Maple Kite Cafe"]
        let areas = ["Old Wharf", "Linden Hill", "Quince Place"]
        let directory = labels.indices.map { i in
            SocialMapPlace(id: "\(i)", name: labels[i], address: "\(11+i) Summer Ave, " + areas[i] + ", " + city,
                           latitude: 49, longitude: -78, coffeeCategory: true, locality: city, district: areas[i])
        }
        for (format, heading) in ["My Oak Bay coffee guide", "3 coffee stops in Oak Bay",
                                  "My Oak Bay coffee walk", "The Oak Bay coffee tour continues"].enumerated() {
            let records = labels.indices.map { k -> String in
                let lead = ["#\(k+1) • ", "0\(k+1) ", "Stop \(k+1)\n", "\(k+1). "][format]
                let details = format == 3 ? " — \(11+k) Summer Avenue, " : "\n"
                return lead + labels[k] + details + areas[k]
            }
            let title = format == 3 ? ([heading] + records).joined(separator: "\n") : heading
            let frames = format == 3 ? [] : records.enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset * 8, text: $0.element)
            }
            let post = try tiktok(["desc": title])
            let facts = SocialPostEvidence(caption: title, media: frames, cues: [])
            let options = SocialVenueTimeline.candidates(post, facts).compactMap { $0.checked(directory) }
            #expect(options.map(\.name) == labels, "\(format)")
            #expect(options.map(\.area) == areas, "\(format)")
            #expect(options.allSatisfy { $0.city == city && $0.chosen == nil && $0.requiresLocationConfirmation == true })
            if format == 3 {
                #expect(options.compactMap(\.tag?.street) == labels.indices.map { "\(11+$0) Summer Avenue" })
            }
        }
    }


    @Test func anUnfinishedTourSubtitleDoesNotEraseSeparateStorefronts() throws {
        let post = try tiktok(["desc": "Coffee crawl in Lime Hollow"])
        let signs: [SocialEvidence] = [
            .init(kind: .frame, position: 7, text: "Cascade Coffee"),
            .init(kind: .frame, position: 19, text: "Silver Clay Cafe"),
            .init(kind: .frame, position: 28, text: "Cedar Moon Coffee"),
            .init(kind: .frame, position: 46, text: "Grain Mill Cafe")
        ]
        for caption in ["We decided to skip", "They were skipping…", "So we skipped"] {
            let frame = SocialEvidence(kind: .frame, position: 24, text: caption)
            let facts = SocialPostEvidence(caption: post.caption, media: signs + [frame], cues: [])
            let stops = SocialVenueTimeline.candidates(post, facts)
            #expect(stops.map(\.second) == signs.map(\.position), "\(caption)")
            for stop in stops where (18...29).contains(stop.second) {
                #expect(stop.checked([]) == nil && stop.checked(nil) == nil)
                let place = SocialMapPlace(id: String(stop.second), name: stop.name, address: "8 Belt Lane, Lime Hollow",
                                           latitude: 38, longitude: -94, coffeeCategory: true, locality: "Lime Hollow")
                var fuzzy = place
                fuzzy.name += " Shop"
                #expect(stop.checked([fuzzy]) == nil)
                let row = try #require(stop.checked([place]))
                #expect(row.choices == [place] && row.chosen == nil && row.requiresLocationConfirmation == true)
            }
        }
    }

    @Test func aTargetedTourWarningOrAnAdjacentCutStillVetoesTheSign() throws {
        let post = try tiktok(["desc": "Coffee guide in High Meadow"])
        let signs: [SocialEvidence] = [
            .init(kind: .frame, position: 3, text: "Copper Valley Cafe"),
            .init(kind: .frame, position: 26, text: "Mango Fern Coffee"),
            .init(kind: .frame, position: 41, text: "Copper Birch Cafe")
        ]
        for text in ["Skip Mango Fern Coffee.", "We skipped Mango Fern Coffee.", "Don’t visit Mango Fern Coffee",
                     "We skipped this place", "We skipped\nMango Fern Coffee", "Paid partnership", "Sponsored by a brand",
                     "Do not visit", "We didn’t go", "Skip it"] {
            for kind in [SocialEvidence.Kind.frame, .speech] {
                let cue = SocialEvidence(kind: kind, position: 22, text: text)
                let facts = SocialPostEvidence(caption: post.caption, media: signs + [cue], cues: [])
                #expect(SocialVenueTimeline.candidates(post, facts).map(\.second) == [3, 41], "\(text)")
            }
        }
        for time in [25, 26, 27] {
            let cut = SocialEvidence(kind: .frame, position: time, text: "We decided to skip")
            let facts = SocialPostEvidence(caption: post.caption, media: signs + [cut], cues: [])
            #expect(SocialVenueTimeline.candidates(post, facts).map(\.second) == [3, 41])
        }
    }

    @Test func aNarratedOmissionMustNotEraseOtherIndependentlyPrintedStops() throws {
        let post = try tiktok(["desc": "My coffee tour in Stone Heights"])
        let signs: [SocialEvidence] = [
            .init(kind: .frame, position: 7, text: "Peridot Cafe"),
            .init(kind: .frame, position: 32, text: "Orbit Mill Coffee"),
            .init(kind: .frame, position: 41, text: "Canyon Pearl Cafe"),
            .init(kind: .frame, position: 74, text: "Viridian Coffee")
        ]
        let cut = SocialEvidence(kind: .frame, position: 37, text: "We skipped")
        let cue = SocialEvidence(kind: .speech, position: 35, text: "Oh, we just realized that we skipped")
        func stops(_ line: String, track: String? = nil, extra: [SocialEvidence] = []) -> [SocialVenueTimeline.Candidate] {
            let detail = SocialEvidence(kind: .speech, position: 38, text: line)
            let subtitle = SocialEvidence(kind: .speech, position: cue.position, text: track ?? cue.text)
            let facts = SocialPostEvidence(caption: post.caption, media: signs + [cut, detail] + extra, cues: [subtitle])
            return SocialVenueTimeline.candidates(post, facts)
        }
        for aside in ["We realised we'd skipped Oak View.", "We just noticed we completely skipped the East Marsh neighborhood."] {
            let all = stops(aside)
            #expect(all.map(\.second) == signs.map(\.position))
            for item in all where (30...42).contains(item.second) {
                #expect(item.exactListingOnly && !item.reviewIfMissing && !item.canSearchCategory)
                let match = SocialMapPlace(id: "branch", name: item.name, address: "45 Rain Rd, Stone Heights",
                                           latitude: 32, longitude: -111, coffeeCategory: true, locality: "Stone Heights")
                var fuzzy = match
                fuzzy.name += " aka Other"
                #expect(item.checked(nil) == nil && item.checked([fuzzy]) == nil)
                let shop = try #require(item.checked([match]))
                #expect(shop.choices == [match] && shop.chosen == nil && shop.requiresLocationConfirmation == true)
            }
        }
        for object in ["Orbit", "The Orbit Mill", "Orbitmill", "Orbyt Mill", "Orbit Mili"] {
            let nearby = stops("We realized we skipped \(object).")
            #expect(nearby.map(\.second) == [7, 41, 74], "\(object)")
        }
        for warning in ["Skip Orbit Mill Coffee.", "We realized we skipped Orbit Mill Coffee.",
                        "We skipped the next place.", "Don’t visit this one.", "We realized we skipped it.",
                        "We realized we skipped a shop.", "We realized we skipped.", "Paid partnership",
                        "We realized we skipped Oak View. Do not visit!", "We realized we skipped Oak View, aka Orbit."] {
            #expect(stops(warning).map(\.second) == [7, 74], "\(warning)")
        }
        let complete = "We realized we skipped Oak View."
        #expect(stops(complete, track: "We realized we skipped Canyon Pearl.").map(\.second) == [7, 74])
        let promo = SocialEvidence(kind: .frame, position: 37, text: "Sponsored by our partner")
        #expect(stops(complete, extra: [promo]).map(\.second) == [7, 74])
        let direct = SocialEvidence(kind: .speech, position: 37, text: "Skip this cafe.")
        #expect(stops(complete, extra: [direct]).map(\.second) == [7, 74])
    }

    @Test func aRetrospectiveCanFollowAnEvaluationWithoutBorrowingAnUnrelatedCaption() throws {
        let page = try tiktok(["desc": "Favorite coffee shops in Iron Valley"])
        let scenes: [SocialEvidence] = [
            .init(kind: .frame, position: 9, text: "Magnolia Coffee"),
            .init(kind: .frame, position: 48, text: "We stopped at Tin Harbor Cafe for an espresso."),
            .init(kind: .frame, position: 56, text: "Orchid Loft Coffee serves a great latte."),
            .init(kind: .frame, position: 72, text: "Gale Cafe")
        ]
        let aside = "Their cortado was wonderful. Then we realized we had skipped"
        func read(_ line: String, continued: String? = nil, speech: String? = nil,
                  fragment: Bool = true) -> [Int] {
            var media = scenes, track = [SocialEvidence(kind: .speech, position: 51, text: line)]
            if fragment { media.append(.init(kind: .frame, position: 53, text: "We skipped")) }
            if let speech { media.append(.init(kind: .speech, position: 54, text: speech)) }
            if let continued { track.append(.init(kind: .speech, position: 55, text: continued)) }
            let facts = SocialPostEvidence(caption: page.caption, media: media, cues: track)
            return SocialVenueTimeline.candidates(page, facts).map(\.second)
        }
        let complete = "We realized we had skipped Birch Point."
        let times = scenes.map(\.position)
        #expect(read(aside, speech: complete) == times)
        #expect(read(aside + " Birch Point.") == times)
        #expect(read(aside, continued: "Birch Point.") == times)
        #expect(read(aside, continued: "Orchid Loft.") == [9, 48, 72])
        #expect(read(aside, continued: "Tin Harbor.") == [9, 56, 72])
        #expect(read(aside) == [9, 72])
        #expect(read(aside, continued: "Birch Point.", fragment: false) == [9, 72])
        for bad in ["Do not visit. ", "We didn’t go. ", "Sponsored by our partner. ", "Skip Tin Harbor. ", "I never went to this place. "] {
            #expect(read(bad + aside, speech: complete) == [9, 72])
        }
        #expect(read("We skipped Tin Harbor and then we realized we skipped Birch Point.", speech: complete) == [9, 72])
        #expect(read(aside, continued: "Tin Harbor.", speech: complete) == [9, 72])
        #expect(read(aside, continued: "the Birch Point neighborhood.") == times)
        for tail in ["this spot", "Mason Coffee", "the place", "Order now.", "Don't go there.", "I met a friend."] {
            #expect(read(aside, continued: tail) == [9, 72], "\(tail)")
        }
    }

    @Test func aLiteralCafeTitleCanShareAnOverlayWithANarratorsComment() throws {
        let page = try tiktok(["desc": "Cafe tour in Winter Bluff"])
        func read(_ title: String, omitted: String = "Wheat Point") -> [SocialVenueTimeline.Candidate] {
            let media: [SocialEvidence] = [
                .init(kind: .frame, position: 8, text: "Evergreen Cafe"),
                .init(kind: .frame, position: 36, text: title),
                .init(kind: .frame, position: 40, text: "We skipped"),
                .init(kind: .frame, position: 56, text: "Basket Coffee")
            ]
            let cue = SocialEvidence(kind: .speech, position: 39, text: "We noticed we skipped \(omitted).")
            let facts = SocialPostEvidence(caption: page.caption, media: media, cues: [cue])
            return SocialVenueTimeline.candidates(page, facts).filter { $0.second == 36 }
        }
        for line in ["Gold Petal Cafe I love the soft light.", "Gold Petal Cafe I think they changed the chairs."] {
            let found = read(line)
            #expect(found.map(\.name) == ["Gold Petal Cafe"])
            #expect(found.allSatisfy { $0.exactListingOnly && !$0.canSearchCategory && $0.checked([]) == nil })
            #expect(read(line, omitted: "Goldpetal").isEmpty)
            #expect(read(line, omitted: "Petal").isEmpty)
        }
        for line in ["Gold Petal Cafe I love the coffee mugs.", "Gold Petal Cafe I like this paid partnership.",
                     "Gold Petal Cafe I think you should avoid it.", "Gold Petal Cafe I love where I work.",
                     "Gold Petal Cafe I love their online shop.", "Gold Petal Cafe I think it was a commercial.",
                     "Gold Petal Cafe I think it is a sponsor.", "Gold Petal @friend Cafe", "Gold Petal I like the seats."] {
            #expect(read(line).isEmpty, "\(line)")
        }
    }

    @Test func indexedFramesSeparateATownFromTheDistrictOnEachStop() throws {
        let names = ["Burnt Orange Cafe", "Quiet Hour Coffee"]
        let neighborhoods = ["Market Row", "Heron Park"]
        let options = names.indices.map { i in
            SocialMapPlace(id: names[i], name: names[i], address: "8 Laurel Drive, " + neighborhoods[i] + ", Linden Bay",
                           latitude: 46, longitude: -76, coffeeCategory: true, locality: "Linden Bay", district: neighborhoods[i])
        }
        let contexts = ["Our Linden Bay coffee recommendations", "Two days in Linden Bay with coffee",
                        "Linden Bay coffee collection", "A few stops from our Linden Bay itinerary"]
        for (format, caption) in contexts.enumerated() {
            var fields: Fields = ["desc": caption]
            let media = names.indices.map { i -> SocialEvidence in
                let heading = ["Stop \(i+1)\n", "\(i+1) · ", "\(i+1). ", "0\(i+1) "][format]
                return .init(kind: .frame, position: 3 + 8*i, text: heading + names[i] + "\n" + neighborhoods[i])
            }
            if format == 2 {
                fields["desc"] = ([caption] + names.indices.map { i in
                    "\(i+1). " + names[i] + " – 8 Laurel Drive, " + neighborhoods[i]
                }).joined(separator: "\n")
            }
            let post = try tiktok(fields)
            let facts = SocialPostEvidence(caption: post.caption, media: format == 2 ? [] : media, cues: [])
            #expect(SocialVenueTimeline.isTour(post.caption, facts), "\(format)")
            let labels = SocialVenueTimeline.candidates(post, facts).compactMap { $0.checked(options) }
            #expect(labels.map(\.name) == names, "\(format)")
            #expect(labels.map(\.area) == neighborhoods, "\(format)")
            #expect(labels.allSatisfy { $0.city == "Linden Bay" && $0.selectedID == nil })
        }
    }

    @Test func localDistrictConfirmationMustComeFromTheRightUtterance() throws {
        let labels = ["First Stone Workshop", "Briar Cup Coffee", "Fir Clock Cafe"]
        let areas = ["Southbank", "Mariner Fields", "Lily Square"]
        let visit = ["We picked First Stone Workshop for the best cortado in Southbank.",
                     "Briar Cup Coffee brings us back to Mariner Fields.",
                     "Over in Lily Square, Fir Clock Cafe served a great coffee."]
        let places = labels.indices.map { k in
            SocialMapPlace(id: labels[k], name: labels[k], address: "7 Hill Street, " + areas[k] + ", Pine Harbor",
                           latitude: 47, longitude: -72, coffeeCategory: true, locality: "Pine Harbor", district: areas[k])
        }
        let clip = try tiktok(["desc": "Three coffee shops we visited in Pine Harbor."])
        let media = labels.indices.flatMap { k -> [SocialEvidence] in
            [.init(kind: .frame, position: k*14+3, text: labels[k]), .init(kind: .speech, position: k*14+2, text: visit[k])]
        }
        let observations = SocialPostEvidence(caption: clip.caption, media: media, cues: [])
        let candidates = SocialVenueTimeline.candidates(clip, observations)
        let entries = candidates.compactMap { $0.checked(places) }
        #expect(entries.map(\.name) == labels)
        #expect(entries.map(\.area) == areas)
        #expect(entries.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
        let shifted = places.indices.map { k -> SocialMapPlace in
            var mismatch = places[k]
            mismatch.district = areas[(k+1) % areas.count]
            return mismatch
        }
        #expect(candidates.compactMap { $0.checked(shifted) }.allSatisfy { $0.area.isEmpty })
    }


    @Test func independentlyRepeatedSignageAndSpeechNeedOnePublicContext() {
        for (title, speech, caption, city, query) in [
            ("Cinder & Clay", "An espresso at Cinder & Clay was the highlight.",
             "Coffee before lunch in South Hill.", "Mosaic Bay", "Cinder & Clay, South Hill, Mosaic Bay"),
            ("Juniper Arc", "We started chez Juniper Arc pour un cortado.",
             "Les cafes à la Place Verte.", "Mosaic Bay", "Juniper Arc, Place Verte, Mosaic Bay"),
            ("Marfil Claro", "Afuera de Marfil Claro tomamos cafe.",
             "Walking around South Hill.", "Mosaic Bay", "Marfil Claro, South Hill, Mosaic Bay"),
            ("A sign that reads Wild Iris.", "I walked past Wild Iris in the rain.",
             "One more coffee in Mosaic Bay.", nil, "Wild Iris, Mosaic Bay"),
            ("Lark House", "Lark House is a friendly coffee shop.",
             "New cafe in Mosaic Bay.", nil, "Lark House, Mosaic Bay")
        ] {
            let evidence = [SocialEvidence(kind: .frame, position: 0, text: title),
                            .init(kind: .speech, position: 9, text: speech)]
            let lead = SocialCafeTag.locationClue(city, caption: caption, evidence: evidence, introductionOnly: true)
            #expect(lead?.query == query && lead?.tag?.cityOnly == true && lead?.requiresLocationConfirmation == true, "\(title)")
        }
        for (title, speech) in [("White Rail", "The promo code at White Rail is good for tomorrow."),
                                ("Market Road", "Our friends live at Market Road."),
                                ("Almond Cream", "Almond Cream is my favorite topping."),
                                ("North Orchard", "I arrived at @North Orchard to see my sister."),
                                ("Peach Cream", "Sweet pastries by Orchard Hill are on sale."),
                                ("My Friend", "Yesterday I met my friend at the coffee shop.")] {
            let evidence = [SocialEvidence(kind: .frame, position: 0, text: title),
                            .init(kind: .speech, position: 9, text: speech)]
            #expect(SocialCafeTag.locationClue("Mosaic Bay", caption: "Coffee in town.", evidence: evidence,
                                                introductionOnly: true) == nil, "\(title)")
        }
    }

    @Test func attributedServingsKeepASeparatePlaceOnlyWhenItIsIdentifiable() {
        let cases = [
            ("A lovely latte at Crimson Cafe, East Wharf, Linden.", "Crimson Cafe, East Wharf, Linden"),
            ("The coffee shop Pear Story in East Wharf, Linden. I made that flat white.", "Pear Story, East Wharf, Linden"),
            ("The cappuccino we ordered at Juniper Cloud in Linden yesterday.", "Juniper Cloud, Linden"),
            ("Linden coffee recommendations → Ivy Roasters. The drink was delicious.", "Ivy Roasters, Linden")
        ]
        for (caption, query) in cases {
            let candidate = SocialCafeTag.locationClue(nil, caption: caption, evidence: [], introductionOnly: true)
            #expect(candidate?.query == query && candidate?.requiresLocationConfirmation == true, "\(caption)")
        }
        let clips = [SocialEvidence(kind: .speech, position: 4, text: "I filmed Ivy Roasters where they taught me the pour.")]
        let place = SocialCafeTag.locationClue(nil, caption: "A cup of coffee in East Wharf, Linden.",
                                              evidence: clips, introductionOnly: true)
        #expect(place?.query == "Ivy Roasters, East Wharf, Linden")
        for line in ["The coffee shop in East Wharf was lovely.",
                     "I work at Crimson Cafe, East Wharf, Linden.",
                     "Morning coffee treats → French Toast.",
                     "A paid partnership at Crimson Cafe, East Wharf, Linden.",
                     "The drink we ordered at my apartment in Linden yesterday.",
                     "The milk we got at Summer School in Linden last week."] {
            #expect(SocialCafeTag.locationClue(nil, caption: line, evidence: [], introductionOnly: true) == nil, "\(line)")
        }
    }


    @Test func numberedVisitsRepeatedWithoutATownStayLocalUntilTheOwnerSearches() throws {
        let names = ["Pearl Dock Cafe", "Amber Gull Roasters"]
        let listing = "A few cafe stops to remember\n1) \(names[0])\n2) \(names[1])"
        let post = try tiktok(["desc": listing])
        for (sequence, supported) in [([0, 1], true), ([1, 0], false), ([0], false), ([0, 0], false)] {
            let cards = sequence.enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset * 6,
                               text: "Stop \($0.offset+1) • " + names[$0.element].uppercased())
            }
            let observed = SocialPostEvidence(caption: listing, media: cards, cues: [])
            let rows = SocialVenueTimeline.candidates(post, observed).compactMap { $0.checked(nil) }
            #expect(rows.map(\.name) == (supported ? names : []), "\(sequence)")
            #expect(rows.allSatisfy { !$0.awaitsLookup && $0.directoryChecked == true && $0.city.isEmpty
                && $0.requiresLocationConfirmation == true && $0.choices.isEmpty && $0.selectedID == nil })
        }
        for label in ["Vanilla Bean Espresso", "Spiced Pear Coffee"] {
            let drinks = "Two favorite drinks today\n1. Apple Spice Coffee\n2. " + label
            let menu = try tiktok(["desc": drinks])
            let labels = [SocialEvidence(kind: .frame, position: 1, text: "01 Apple Spice Coffee"),
                          SocialEvidence(kind: .frame, position: 9, text: "02 " + label)]
            let observations = SocialPostEvidence(caption: drinks, media: labels, cues: [])
            #expect(SocialVenueTimeline.candidates(menu, observations).compactMap { $0.checked(nil) }.isEmpty)
        }
    }

    @Test func aSharedUtteranceDoesNotAssociateOneDistrictWithTwoStops() throws {
        let names = ["Briar Hill Cafe", "Cedar Ship Coffee"]
        let post = try tiktok(["desc": "Two coffee shops we visited", "poi": cityTag])
        let cards = names.enumerated().map { SocialEvidence(kind: .frame, position: 7 + $0.offset * 3, text: $0.element) }
        let spoken = "We went to \(names[0]) and then stopped for a drink at \(names[1]) in Red Gardens."
        let facts = SocialPostEvidence(caption: post.caption, media: cards, cues: [.init(kind: .speech, position: 8, text: spoken)])
        let places = names.map { SocialMapPlace(id: $0, name: $0, address: "55 Main Street, Red Gardens, Pine Harbor",
                              latitude: 47, longitude: -73, coffeeCategory: true, locality: "Pine Harbor", district: "Red Gardens") }
        let stops = SocialVenueTimeline.candidates(post, facts).compactMap { $0.checked(places) }
        let first = try #require(stops.first { $0.name == names[0] })
        #expect(first.area.isEmpty && first.chosen == nil)
    }

    @Test func unrelatedNarrationCannotAttachANeighborhoodToATaggedBusiness() throws {
        let post = try tiktok(["desc": "A stop at Briar Hill Cafe before our show.",
                               "poi": ["name": "Briar Hill Cafe", "city": "Lark Town", "ttTypeNameTiny": "Coffee Shop"]])
        let tagged = try #require(post.taggedCafe)
        for (words, district) in [("Briar Hill Cafe was in Laurel Grove.", "Laurel Grove"),
                                  ("We saw a great concert in Laurel Grove.", "")] {
            var findings = SocialFindings()
            findings.cafes = [tagged]
            SocialVenueTimeline.refine(&findings, post: post, evidence: [.init(kind: .speech, position: 5, text: words)])
            #expect(findings.cafes.first?.area == district, "\(words)")
        }
    }


    @Test func aCoffeeWordInAnUnrelatedLocationCategoryIsNotACafeTag() {
        for kind in ["Music Venue", "Art Gallery", "Community Center", "Craft Workshop", "Performing Arts", "College"] {
            let tagged = ["name": "Coffee Story", "city": "West Street", "category_name": kind,
                          "ttTypeNameTiny": kind, "address": "101 Oak Ave"]
            let caption = "We stopped for espresso before the class."
            #expect(SocialCafeTag.instagram(tagged, caption: caption) == nil, "\(kind)")
            #expect(SocialCafeTag.read(tagged, caption: caption) == nil)
            #expect(SocialCafeTag.venueToCheck(tagged, caption: caption) == nil)
        }
    }

    @Test func routeCardsAssociateEachWrittenAddressWithItsOwnPlace() throws {
        let city = "Maple Haven"
        let names = ["Cirrus Cafe", "Quiet Hill Coffee"]
        let streets = ["30 Lark Avenue", "19 Gate Street"]
        let areas = ["North Orchard", "East Bench"]
        for layout in 0...4 {
            let lines = names.indices.map { i in
                let label = names[i]
                let street = streets[i]
                let district = areas[i]
                return ["📍 \(label) • \(street), \(district), \(city)",
                        "📌\(label) — \(street) — \(district) — \(city)",
                        "☕ \(label)\n📍 \(street), \(district), \(city)",
                        "📍 \(label)\n\(street)\n\(district), \(city)",
                        "📍 \(label), \(street), \(district), \(city)"][layout]
            }
            let caption = "Coffee stops\n" + lines.joined(separator: layout == 4 ? "; " : "\n")
            let post = try tiktok(["desc": caption])
            var found = SocialReader.read(source: source, caption: caption)
            SocialVenueTimeline.refine(&found, post: post, evidence: [])
            #expect(found.cafes.map(\.name) == names, "\(layout)")
            #expect(found.cafes.map(\.area) == areas && found.cafes.allSatisfy { $0.city == city }, "\(layout)")
            #expect(found.cafes.compactMap(\.tag?.street) == streets, "\(layout)")
            #expect(found.cafes.allSatisfy { $0.selectedID == nil && $0.requiresLocationConfirmation == true })
        }
        let rejected = ["📍 Jana's home • 1 Red Street, East Bench, Maple Haven",
                        "📍 @Bayside Coffee • 3 Lark Lane, East Bench, Maple Haven",
                        "📍Private Coffee • 42 Bridge Street, West Docks, Maple Haven",
                        "📌 Morning Coffee, 9 oz Milk, Blue Bay",
                        "📍 Field Cafe — 1 Star Road, Grab Your Drink",
                        "📍 Studio Gallery, 12 Branch Street, West Docks"]
        for caption in rejected {
            let post = try tiktok(["desc": caption])
            var found = SocialFindings()
            SocialVenueTimeline.refine(&found, post: post, evidence: [])
            #expect(found.cafes.isEmpty, "\(caption)")
        }
    }

    @Test func namedStopsFromPicturesDoNotConfuseAPinForABusiness() throws {
        let caption = "Coffee shops in Pine Harbor"
        let post = try tiktok(["desc": caption])
        let names = ["Pear Leaf", "Brisk Tide Coffee"]
        let areas = ["Garden Hill", "Shale Bay"]
        let directory = names.indices.map { i in
            SocialMapPlace(id: String(i), name: names[i], address: "101 Day Way, " + areas[i] + ", Pine Harbor",
                           latitude: 38, longitude: -109, coffeeCategory: true, locality: "Pine Harbor", district: areas[i])
        }
        for layout in 0...4 {
            let slides = names.indices.map { i -> SocialEvidence in
                let values = ["\(names[i])\n📍\(areas[i])", "☕ \(names[i]) 📍 \(areas[i])",
                              "📌 \(names[i]) (\(areas[i]))", "\(i+1). \(names[i])\n📍\(areas[i])",
                              "☕ \(names[i])\n📍 \(areas[i])\nTry the espresso."]
                return .init(kind: .frame, position: i + 1, text: values[layout])
            }
            let facts = SocialPostEvidence(caption: caption, media: slides, cues: [])
            let clues = SocialVenueTimeline.candidates(post, facts)
            let result = clues.compactMap { $0.checked(directory) }
            #expect(result.map(\.name) == names && result.map(\.area) == areas, "\(layout)")
            #expect(result.allSatisfy { $0.requiresLocationConfirmation == true && $0.selectedID == nil })
            #expect(clues.compactMap { $0.checked([]) }.isEmpty)
            let wrong = directory.map { place -> SocialMapPlace in
                var other = place
                other.district = "Whistle Hollow"
                other.address = "21 Orchard Way, Whistle Hollow, Pine Harbor"
                return other
            }
            #expect(clues.compactMap { $0.checked(wrong) }.allSatisfy { $0.choices.isEmpty })
        }
    }

    @Test func briefSignsAndVerbalAttributionRequireIndependentSupport() {
        for image in ["A shop sign reads “Blue Wax”.", "A storefront with a sign saying Blue Wax.",
                      "A cafe window with the words 'Blue Wax' written above the door."] {
            let evidence = [SocialEvidence(kind: .frame, position: 0, text: image),
                            .init(kind: .speech, position: 2, text: "We had a cappuccino at Blue Wax this afternoon.")]
            let lead = SocialCafeTag.locationClue(nil, caption: "A coffee tour in Storm Bay.", evidence: evidence,
                                                 introductionOnly: true)
            #expect(lead?.name == "Blue Wax" && lead?.city == "Storm Bay", "\(image)")
        }
    }

    @Test func spokenItinerariesCanCrossStopsWithinTheSameCaptionCue() throws {
        let caption = "A few coffee stops in Copper Ridge"
        let post = try tiktok(["desc": caption])
        let places = [("Blue Quill", "Amber Park"), ("Orchid Street Cafe", "Clear Lake"), ("Violet Coffee", "West Beach")]
        let options = places.enumerated().map { i, pairing in
            SocialMapPlace(id: String(i), name: pairing.0, address: "14 Rain Row, " + pairing.1 + ", Copper Ridge",
                           latitude: 46, longitude: -77, coffeeCategory: true, locality: "Copper Ridge", district: pairing.1)
        }
        for lines in [["Our first stop was Blue Quill in Amber Park.",
                       "We stopped by Orchid Street Cafe in Clear Lake.",
                       "Then we went to Violet Coffee in West Beach."],
                      ["First stop: Blue Quill, Amber Park.",
                       "Next stop: Orchid Street Cafe, Clear Lake.",
                       "Last stop: Violet Coffee, West Beach."]] {
            for wrapped in [lines, [lines.joined(separator: " ")]] {
                let audio = wrapped.enumerated().map { SocialEvidence(kind: .speech, position: 8 * $0.offset, text: $0.element) }
                let facts = SocialPostEvidence(caption: caption, media: [], cues: audio)
                let proposed = SocialVenueTimeline.candidates(post, facts)
                let stops = proposed.compactMap { $0.checked(options) }
                #expect(stops.map(\.name) == places.map(\.0) && stops.map(\.area) == places.map(\.1), "\(wrapped)")
                #expect(stops.allSatisfy { $0.selectedID == nil && $0.requiresLocationConfirmation == true })
                #expect(proposed.compactMap { $0.checked(nil) }.isEmpty)
            }
        }
        let noise = ["We stopped by my mother's house in Amber Park.", "Next stop: @Orchid Street Cafe, Clear Lake.",
                     "Our first stop was a bag of coffee in Amber Park.", "Sponsored by Violet Coffee in West Beach.",
                     "The first stop was River Museum where we drank our own coffee.",
                     "Our first stop was the workshop in Town Square."]
        let voice = noise.enumerated().map { SocialEvidence(kind: .speech, position: 8 * $0.offset, text: $0.element) }
        let unsupported = SocialPostEvidence(caption: caption, media: [], cues: voice)
        #expect(SocialVenueTimeline.candidates(post, unsupported).compactMap { $0.checked(options) }.isEmpty)
    }

    @Test func anUnresolvedVisualNeighborhoodCannotSurviveAsTheVenueName() throws {
        let caption = "Coffee shops in Glen Orchard"
        let post = try tiktok(["desc": caption])
        for card in ["Sky Blue Coffee\n📍 Cedar Vale", "Sky Blue Coffee 📍 Cedar Vale",
                     "1. Sky Blue Coffee\n📍 Cedar Vale", "☕️ Sky Blue Coffee\n📍 Cedar Vale\nTry the espresso."] {
            let evidence = [SocialEvidence(kind: .slide, position: 2, text: card)]
            var findings = SocialReader.read(source: source, caption: caption, supplemental: evidence)
            SocialVenueTimeline.refine(&findings, post: post, evidence: evidence)
            #expect(!findings.cafes.contains { $0.name == "Cedar Vale" }, "\(card)")
        }
        let label = SocialEvidence(kind: .slide, position: 2, text: "📍 Park Gate Coffee")
        var original = SocialReader.read(source: source, caption: caption, supplemental: [label])
        SocialVenueTimeline.refine(&original, post: post, evidence: [label])
        #expect(original.cafes.map(\.name) == ["Park Gate Coffee"])
    }

    @Test func aWorkshopOrGalleryAddressNeedsEvidenceOfAShop() {
        for place in ["City Museum", "Grove Craft Workshop", "Grey Birch Gallery", "Summer Art Center"] {
            let caption = "Coffee after our group visit!\n📍 " + place + ", Sand Hill"
            #expect(SocialReader.read(source: source, caption: caption).cafes.isEmpty, "\(place)")
        }
        let cafe = SocialCafeTag.instagram(["name": "Cherry Cup Cafe", "city": "Tule River",
                                            "category_name": "Restaurant"], caption: "The corner seats are my favorite.")
        #expect(cafe?.needsCheck == true)
    }

    @Test func aNoncoffeeVetoIsLimitedToExplicitIncompatibleBusinessCategories() {
        let label = "Grey Silk"
        for broad in ["City", "Town", "District", "Place and Address", "Other Places", "Neighborhood",
                      "County", "Region", "Local Business", "Point of Interest", "Food and Drink", "Coffee Shop",
                      "Restaurant", "Bakery", ""] {
            #expect(SocialCafeTag.incompatibleName(["name": label, "category": broad], type: nil) == nil, "\(broad)")
            #expect(SocialCafeTag.incompatibleName(["name": label], type: broad) == nil, "\(broad)")
        }
        for type in ["Gallery", "School", "Performing Arts", "Museum", "Photography Studio"] {
            #expect(SocialCafeTag.incompatibleName(["name": label, "category_name": type], type: nil) == label)
            #expect(SocialCafeTag.incompatibleName(["name": label], type: type) == label)
        }
        #expect(SocialCafeTag.incompatibleName(["name": "@Grey Silva"], type: "Art Center") == nil)
    }

    @Test func anAddressCardStaysWithItsOwnShopBesideARecipe() throws {
        let name = "Willow Branch Coffee"
        let town = "Marl Point"
        let area = "Silver Wharves"
        let street = "68 Sparrow Drive"
        let drink = "Rose Latte\n1 shot espresso\n130 ml oat milk\n1 tsp rose syrup\nStir the syrup into espresso. Add oat milk."
        let right = SocialMapPlace(id: "correct", name: name, address: "\(street), \(area), \(town)",
                                   latitude: 38, longitude: 12, coffeeCategory: true, locality: town, district: area)
        var other = right
        other.id = "elsewhere"
        other.address = "11 Sparrow Drive, \(area), \(town)"
        for label in ["\(name)\nAddress: \(street)\n\(area), \(town)", "\(name)\n\(street)\n\(area)\n\(town)",
                      "\(name) • \(area), \(town)\n\(street)", "\(name)\n\(street)\n📍 \(area), \(town)"] {
            for written in [false, true] {
                let caption = written ? drink + "\n\n" + label : drink
                var post = try tiktok(["desc": caption])
                if label.split(whereSeparator: \.isNewline).count == 4 { post.taggedCity = town }
                let media = written ? [] : [SocialEvidence(kind: .frame, position: 7, text: label)]
                var found = SocialReader.read(source: source, caption: caption, supplemental: media)
                let recipes = found.recipes
                SocialVenueTimeline.refine(&found, post: post, evidence: media)
                #expect(found.recipes == recipes && recipes.count == 1)
                #expect(found.cafes.map(\.query) == ["\(name), \(street), \(area), \(town)"], "\(label)")
                guard !found.cafes.isEmpty else { continue }
                found.cafes[0].resolve([other, right])
                #expect(found.cafes[0].choices == [right] && found.cafes[0].chosen == nil)
                var pending = SocialTicket(owner: "guest", source: source, findings: found)
                pending.confirm(.whenReady)
                #expect(!pending.readyIDs(automatic: true).contains(found.cafes[0].id))
            }
        }
    }

    @Test func aStreetCanOnlyNarrowAnAlreadyLocatedBranch() throws {
        let name = "Azure Tern Cafe"
        let caption = "Two afternoon stops"
        let post = try tiktok(["desc": caption])
        let sign = "\(name)\n📍 31 Croft Lane, Bright Quay, Coral Gate"
        let frame = SocialEvidence(kind: .frame, position: 4, text: sign)
        var card = SocialFindings()
        SocialVenueTimeline.refine(&card, post: post, evidence: [frame])
        let correct = SocialMapPlace(id: "same", name: name, address: "31 Croft Ln, Bright Quay, Coral Gate",
                                     latitude: 30, longitude: 7, coffeeCategory: true, locality: "Coral Gate", district: "Bright Quay")
        var wrong = correct
        wrong.id = "other"
        wrong.address = "51 Croft Lane, Bright Quay, Coral Gate"
        let candidate = SocialVenueTimeline.Candidate(name: name, city: "Coral Gate", second: 4,
                                                      supportedByAuthor: false, supportedBySign: true, introduced: true,
                                                      district: "Bright Quay")
        for rows in [[wrong, correct], [wrong]] {
            let prior = try #require(candidate.checked(rows))
            let merged = SocialVenueTimeline.mergingPins(card.cafes, from: [frame], written: [],
                                                         supported: [prior], candidates: [candidate])
            #expect(merged.count == 1 && merged.first?.chosen == nil)
            if rows.count == 1 { #expect(merged == [prior]) }
            else {
                #expect(merged.first?.choices == [correct])
                #expect(merged.first?.tag?.street == "31 Croft Lane")
            }
        }
    }

    @Test func aPrivateOrDetachedAddressIsNeverBorrowedForAQuery() throws {
        let title = "Heather Dune Coffee"
        let address = "44 Mist Road, Upper Gate, Lark Hill"
        let post = try tiktok(["desc": "A coffee outing"])
        for body in ["🏠\n\(title)\n\(address)", "Our new address\n\(title)\n\(address)",
                     "Private\n\(title)\n\(address)", "\(title)\n555-017-0001, Lark Hill",
                     "\(title)\n3 tablespoons honey, Lark Hill", "\(title)\n\n\(address)"] {
            var result = SocialFindings()
            SocialVenueTimeline.refine(&result, post: post, evidence: [.init(kind: .frame, position: 8, text: body)])
            #expect(!result.cafes.contains { $0.tag?.street.isEmpty == false }, "\(body)")
        }
        var ambiguous = SocialFindings()
        SocialVenueTimeline.refine(&ambiguous, post: post, evidence: [
            .init(kind: .slide, position: 2, text: "\(title)\n44 Mist Road\nLark Hill\nHigh Ceilings")
        ])
        #expect(!ambiguous.cafes.contains { $0.city == "High Ceilings" })
        var unknown = SocialFindings()
        SocialVenueTimeline.refine(&unknown, post: post, evidence: [.init(kind: .slide, position: 1, text: title),
                                                                  .init(kind: .slide, position: 2, text: address)])
        #expect(unknown.cafes.isEmpty)
    }

    @Test func aPersonalAddressWarningAppliesAcrossTheWholePost() throws {
        let title = "Umber Valley Coffee"
        let address = "31 Dreamer Lane, Port Fern"
        let frame = SocialEvidence(kind: .frame, position: 7, text: "\(title)\n\(address)")
        for warning in ["This is my home address", "My apartment", "Private residence",
                        "That’s my house.", "Do not share this address.", "This is where I live."] {
            for channel in ["author", "spoken", "printed"] {
                let caption = channel == "author" ? warning : "Coffee visit."
                let other = SocialEvidence(kind: channel == "spoken" ? .speech : .frame, position: 6, text: warning)
                let blocks = channel == "author" ? [frame] : [other, frame]
                let post = try tiktok(["desc": caption])
                var result = SocialFindings()
                SocialVenueTimeline.refine(&result, post: post, evidence: blocks)
                #expect(result.cafes.isEmpty, "\(channel) \(warning)")
                #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: blocks) == nil, "\(channel) \(warning)")
            }
        }
        for neutral in ["I made this coffee at home.", "A home espresso recipe.", "I live in Port Fern.",
                        "I recreated a drink in my home kitchen.", "My home cafe setup."] {
            let post = try tiktok(["desc": neutral])
            var fresh = SocialFindings()
            SocialVenueTimeline.refine(&fresh, post: post, evidence: [frame])
            #expect(fresh.cafes.first?.tag?.street == "31 Dreamer Lane", "\(neutral)")
        }
    }

    @Test func aLocationPinCannotBridgeABlankLineOrStripAnOriginalWarning() throws {
        let post = try tiktok(["desc": "Coffee visit."])
        let title = "Gossamer Cafe"
        for line in ["📍 \(title)\n\n63 Brook Lane, Braintree", "📍 \(title)\n🏡 63 Brook Lane, Braintree",
                     "\(title)\n   \n📍 63 Brook Lane, Braintree", "🏠 \(title)\n📍 63 Brook Lane, Braintree"] {
            let block = SocialEvidence(kind: .frame, position: 0, text: line)
            var fresh = SocialFindings()
            SocialVenueTimeline.refine(&fresh, post: post, evidence: [block])
            #expect(!fresh.cafes.contains { $0.tag?.street.isEmpty == false }, "\(line)")
            #expect(SocialCafeTag.locationClue(nil, caption: "", evidence: [block])?.tag?.street.isEmpty != false)
        }
        for line in ["14 Pear Tarts, Millbank", "6 Sugar Cookies, Braintree", "4 Fruit Cakes, Braintree"] {
            #expect(SocialCafeTag.addressCard([title, line], city: "Braintree", coffeeContext: true) == nil, "\(line)")
        }
        #expect(SocialCafeTag.addressCard([title, "District: Rosehill"], city: nil, coffeeContext: true) == nil)
    }

    @Test func aNewPrintedStreetAlwaysNeedsTheSamePublicCoffeeListing() throws {
        let name = "Honest Gable Coffee"
        let town = "South Cliffs"
        let poi: Fields = ["name": name, "city": town, "ttTypeNameTiny": "Coffee Shop"]
        let post = try tiktok(["desc": "Coffee here", "poi": poi])
        let tag = try #require(post.taggedCafe)
        var fresh = SocialFindings()
        fresh.cafes = [tag]
        let title = "\(name)\n29 Drum Road, \(town)"
        SocialVenueTimeline.refine(&fresh, post: post, evidence: [.init(kind: .frame, position: 1, text: title)])
        var enriched = try #require(fresh.cafes.first)
        #expect(enriched.query == "\(name), 29 Drum Road, \(town)")
        #expect(enriched.tag?.cityOnly == true)
        let exact = SocialMapPlace(id: "ok", name: name, address: "29 Drum Rd, South Cliffs", latitude: 12,
                                   longitude: 60, coffeeCategory: true, locality: town)
        var hotel = exact
        hotel.id = "other-category"
        hotel.coffeeCategory = false
        var neighbor = exact
        neighbor.id = "short"
        neighbor.name = "Honest Gable"
        var different = exact
        different.id = "elsewhere"
        different.locality = "Upper Hills"
        different.district = town
        enriched.resolve([hotel, neighbor, different, exact])
        #expect(enriched.choices == [exact] && enriched.chosen == nil)
        var owner = SocialFindings()
        owner.cafes = [SocialCafe(name: "Porchside Coffee")]
        SocialVenueTimeline.refine(&owner, post: post, evidence: [.init(kind: .slide, position: 2,
                                                                       text: "Porchside Coffee\n65 Dock Street")])
        #expect(owner.cafes.first?.city == "" && owner.cafes.first?.tag == nil)
    }

    @Test func repeatedCardsCannotHideAnotherBranchOrClaimTwoExistingBranches() throws {
        let name = "Everglade Coffee"
        let town = "Windwick"
        let post = try tiktok(["desc": "Coffee trip"])
        let label = "\(name)\n65 Kelp Lane, \(town)"
        let card = SocialEvidence(kind: .frame, position: 5, text: label)
        let repeats = Array(repeating: card, count: 30)
        let conflict = SocialEvidence(kind: .frame, position: 42, text: "\(name)\n22 Grain Street, \(town)")
        var result = SocialFindings()
        SocialVenueTimeline.refine(&result, post: post, evidence: repeats + [conflict])
        #expect(!result.cafes.contains { $0.tag?.street.isEmpty == false })
        var two = SocialFindings()
        SocialVenueTimeline.refine(&two, post: post, evidence: repeats + [
            .init(kind: .frame, position: 40, text: "Gilded Oak Cafe\n28 Canal Drive, \(town)")])
        #expect(two.cafes.map(\.name) == [name, "Gilded Oak Cafe"])
        let branches = ["Bright Mill", "Pine Hill"].map { area -> SocialCafe in
            var branch = SocialCafe(name: name, city: town, area: area)
            branch.requiresLocationConfirmation = true
            branch.choices = [.init(id: area, name: name, address: "65 Kelp Lane, \(area), \(town)",
                                    latitude: 12, longitude: 60, coffeeCategory: true, locality: town, district: area)]
            return branch
        }
        var prior = SocialFindings()
        prior.cafes = branches
        SocialVenueTimeline.refine(&prior, post: post, evidence: [card])
        #expect(prior.cafes == branches)
        let bound = SocialVenueTimeline.mergingPins(two.cafes, from: [card], written: [], supported: branches, candidates: [])
        #expect(bound == branches)
        var confirmed = branches[0]
        confirmed.choose(confirmed.choices[0])
        var selected = SocialFindings()
        selected.cafes = [confirmed]
        SocialVenueTimeline.refine(&selected, post: post, evidence: [card])
        #expect(selected.cafes == [confirmed])
    }

    @Test func onlyCompleteCardSetsCanSupplyStreetsOrGeographicRoles() throws {
        let caption = "Lunch and coffee"
        let town = "Copper Grove"
        let title = "Moss Stone Coffee"
        let header = "\(title)\n35 Rafter Street"
        let post = try tiktok(["desc": caption])
        let first = SocialEvidence(kind: .frame, position: 2, text: "\(header), \(town)")
        let unscanned = SocialEvidence(kind: .slide, position: 3,
                                      text: String(repeating: "x\n", count: 80) + "\(title)\n45 Sycamore Lane, \(town)")
        let overflow = (1...25).map { i in
            SocialEvidence(kind: .frame, position: i, text: "\(title)\n\(i) Bridge Lane, \(town)")
        }
        for (blocks, complete) in [([first], false), ([first, unscanned], true), (overflow, true)] {
            var result = SocialFindings()
            let previous = SocialCafe(name: title, city: town)
            result.cafes = [previous]
            SocialVenueTimeline.refine(&result, post: post, evidence: blocks, allowStreetRefinement: complete)
            #expect(result.cafes == [previous])
        }
        let district = SocialEvidence(kind: .frame, position: 1, text: "\(header)\n District: New Pier")
        var unknown = SocialFindings()
        SocialVenueTimeline.refine(&unknown, post: post, evidence: [district])
        #expect(!unknown.cafes.contains { $0.city == "New Pier" })
        let known = try tiktok(["desc": caption, "poi": ["name": town, "ttTypeNameTiny": "City"]])
        var located = SocialFindings()
        SocialVenueTimeline.refine(&located, post: known, evidence: [district])
        #expect(located.cafes.first?.city == town && located.cafes.first?.area == "New Pier")
    }

    @Test func twoDistrictsOfOneShopMayEachHaveOneCompatibleCard() throws {
        let title = "Stonecup Cafe"
        let town = "Brindle"
        let areas = ["Old Quay", "Salty Reach"]
        let roads = ["20 Copper Lane", "10 Bay Street"]
        let post = try tiktok(["desc": "Two coffee stops in \(town)."])
        let media = areas.indices.map { i in
            SocialEvidence(kind: .frame, position: i, text: "\(title)\n\(roads[i]), \(areas[i]), \(town)")
        }
        var original = SocialFindings()
        original.cafes = areas.indices.map { i in
            var branch = SocialCafe(name: title, city: town, area: areas[i])
            branch.choices = [.init(id: areas[i], name: title, address: "\(roads[i]), \(areas[i]), \(town)",
                                    latitude: 19, longitude: 5, coffeeCategory: true, locality: town, district: areas[i])]
            return branch
        }
        var enriched = original
        SocialVenueTimeline.refine(&enriched, post: post, evidence: media.reversed())
        #expect(enriched.cafes.compactMap { $0.tag?.street } == roads)
        #expect(enriched.cafes.map(\.id) == original.cafes.map(\.id))
        #expect(enriched.cafes.allSatisfy { $0.requiresLocationConfirmation == true && $0.chosen == nil })
        let cards = enriched.cafes + enriched.cafes
        let result = SocialVenueTimeline.mergingPins(cards.reversed(), from: media, written: [],
                                                      supported: original.cafes, candidates: [])
        #expect(result == enriched.cafes)
    }

    @Test func aPersonalAddressDoesNotDependOnTheOrderOfTheStreetNumber() throws {
        let title = "Gray Weather Coffee"
        for owner in ["My apartment", "Here’s where I live.", "🏠", "This is our house."] {
            for street in ["82 Greenleaf Lane", "Greenleaf Lane, 82", "Evening Star, 78", "67 Swanson"] {
                let sign = "📍 \(title)\n\(street), Candlewick"
                let block = SocialEvidence(kind: .frame, position: 3, text: sign)
                #expect(SocialCafeTag.hasPrivateAddress(owner, evidence: [block]), "\(owner) · \(street)")
                #expect(SocialCafeTag.locationClue(nil, caption: owner, evidence: [block]) == nil, "\(owner) · \(street)")
            }
        }
        for neutral in ["Back to our home town.", "I turned my home into a coffee bar.",
                        "Next, my house blend.", "Our home-brew routine.", "This is my home cafe."] {
            let sign = SocialEvidence(kind: .frame, position: 1, text: "\(title)\n96 Park Avenue, Upper Range")
            #expect(!SocialCafeTag.hasPrivateAddress(neutral, evidence: [sign]), "\(neutral)")
        }
    }

    @Test func explicitBusinessPinsAndSignDeclarationsSupportNonstandardStreetNames() throws {
        let town = "Hawthorne Bay"
        let names = ["Ribbed Fern Coffee", "Three Towns Cafe"]
        let roads = ["71 Golden Gables", "24 Winter Channel"]
        let pins = names.indices.map { "📍\(names[$0]), \(roads[$0]), \(town)" }
        let caption = ["Rainy afternoon.", pins[0], "Then a second stop.", pins[1], "Still raining!"].joined(separator: "\n")
        let post = try tiktok(["desc": caption])
        var result = SocialFindings()
        SocialVenueTimeline.refine(&result, post: post, evidence: [])
        #expect(result.cafes.map(\.name) == names)
        #expect(result.cafes.compactMap { $0.tag?.street } == roads)
        #expect(result.cafes.allSatisfy { $0.requiresLocationConfirmation == true && $0.tag?.cityOnly == true })
        for lead in ["The storefront reads", "A sign shows", "Window showing"] {
            let text = "\(lead) \(names[1]), \(roads[1]), \(town)."
            let image = SocialEvidence(kind: .frame, position: 4, text: text)
            let clue = SocialCafeTag.locationClue(nil, caption: "Coffee visit", evidence: [image])
            #expect(clue?.tag?.street == roads[1], "\(lead)")
            #expect(clue?.city == town && clue?.requiresLocationConfirmation == true, "\(lead)")
        }
        for title in [names[0], "The menu reads " + names[0], "Sponsor " + names[0]] {
            let image = SocialEvidence(kind: .frame, position: 4, text: "\(title), 40 Sugar Tarts, \(town).")
            #expect(SocialCafeTag.locationClue(nil, caption: "Coffee visit", evidence: [image])?.tag?.street.isEmpty != false)
        }
    }

    @Test func aPartialScanCannotChooseBetweenDetachedNumberedSigns() throws {
        let post = try tiktok(["desc": "Favorite coffee stops."])
        let name = "Distant Ribbon Coffee"
        let town = "Freshwood"
        let sign = SocialEvidence(kind: .frame, position: 1, text: name)
        let number = SocialEvidence(kind: .frame, position: 2, text: "25 Spring Lane")
        var shop = SocialCafe(name: name, city: town)
        shop.choices = [.init(id: "one", name: name, address: "25 Spring Lane, Freshwood",
                              latitude: 42, longitude: 1, coffeeCategory: true, locality: town)]
        let conflict = SocialEvidence(kind: .frame, position: 4, text: "54 Sunset Street")
        let variations = [Array(repeating: [sign, number], count: 33).flatMap { $0 } + [sign, conflict],
                          [sign, number, .init(kind: .frame, position: 3, text: String(repeating: "prelude\n", count: 13) + name),
                           conflict]]
        for blocks in variations {
            var result = SocialFindings()
            result.cafes = [shop]
            SocialVenueTimeline.refine(&result, post: post, evidence: blocks)
            #expect(result.cafes == [shop])
        }
    }

    @Test func aMissingMovieCanStillRefineAnUnnumberedTagFromTheCover() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let label = "Sailcloth Coffee"
        let tag: Fields = ["name": label, "city": "Lime Bay", "ttTypeNameTiny": "Cafe"]
        var payload = try tiktok(["desc": "First stop for coffee.", "poi": tag])
        payload.cover = URL(string: image)
        let clip = payload
        let reader = SocialDeviceReader(load: { _ in clip }, cover: { _ in
            label + "\n21 River Road, Lime Bay"
        }, inspect: { _ in throw RecipeImportError.unavailable })
        let initial = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(initial.stage == .caption)
        #expect(initial.findings.cafes.first?.tag?.street == "")
        let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(checked.findings.cafes.count == 1)
        let result = try #require(checked.findings.cafes.first)
        #expect(result.tag?.street == "21 River Road")
        #expect(result.tag?.cityOnly == true && result.chosen == nil)
        #expect(checked.stage == .details && checked.findings.incomplete)
    }

    @Test func aKnownMissingPageCannotNarrowALocationFromAPartialSetOfPhotos() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let entry: Fields = ["imageURL": ["urlList": [image]]]
        let label = "Silk Lane Coffee"
        let tag: Fields = ["name": label, "city": "Sunbury", "ttTypeNameTiny": "Cafe"]
        for count in [1, 2, 11] {
            var album = try tiktok(["imagePost": ["images": Array(repeating: entry, count: count)],
                                    "desc": "A coffee stop", "poi": tag], photo: true)
            album.album?.altTexts = [label + "\n61 Cedar Street, Sunbury"]
            let clip = album
            let reader = SocialDeviceReader(load: { _ in clip }, photo: { _, _ in throw URLError(.timedOut) },
                                            inspect: { _ in Issue.record("Movie lookup"); return .init() })
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.stage == .details && checked.findings.incomplete)
            #expect(checked.findings.cafes.count == 1)
            let shop = try #require(checked.findings.cafes.first)
            #expect(shop.name == label && shop.chosen == nil)
            #expect(shop.tag?.street == (count == 1 ? "61 Cedar Street" : ""))
        }
    }

    @Test func aSingleParsedAddressCannotSuppressOtherExplicitlyLabeledStops() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let names = ["Pilot House Coffee", "Fox Hollow Cafe"]
        let rows = [names[0] + ", 24 Orchard Road, Millbank", names[1] + ", 87 Rain Hollow, Millbank"]
        for marker in ["📍", "📌 ", "Cafe: ", "Location: "] {
            for places in [rows, Array(rows.reversed())] {
                let text = places.map { marker + $0 }.joined(separator: "\n")
                let clip = try tiktok(["desc": text])
                let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 1) })
                let found = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
                #expect(found.recipes.isEmpty, "\(marker)")
                #expect(found.cafes.map(\.query) == places, "\(marker)")
                #expect(found.cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
            }
        }
        let recipe = "Alpine Matcha\n4 g matcha\n125 ml oat milk\nWhisk and pour over ice."
        for label in ["📌 ", "Cafe: ", "Location: "] {
            let clip = try tiktok(["desc": recipe + "\n" + label + rows[0]])
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 1) })
            let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true).findings
            #expect(final.recipes.first?.drink.items.map(\.amount) == [4, 125])
            #expect(final.cafes.map(\.query) == [rows[0]])
        }
    }

    @Test func removingAStepNumberNeverConsumesADecimalPointOrANegativeSign() throws {
        let photos = ["Island Tea", "Step 1", "Step 2", "Step 3"].enumerated().map {
            SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element)
        }
        for measure in ["Step 2: .5", "Step 2. .5", "Step 2 – .5", "Step 2) 0.5",
                        "Step 2.5", "Step 2,5", "Step 2: -5", "Step 2 — −0.5"] {
            let details = ["Pour 175 ml black tea.", measure + " ml orange extract", "Stir gently."].enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset + 2, text: $0.element)
            }
            var result = SocialFindings()
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                   descriptions: details, slides: photos)
            if measure.contains(" .5") || measure.contains(") 0.5") {
                let draft = try #require(result.recipes.first, "\(measure)")
                #expect(draft.drink.items.map(\.amount) == [175, 0.5], "\(measure)")
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(result.recipes.isEmpty, "\(measure)")
            }
        }
    }

    @Test func aFinalPhotoMayShowTheDrinkButCannotContradictTheIngredients() throws {
        let photos = ["Cranberry Tea", "The cranberry layer", "The tea layer", "Ready for the day"].enumerated().map {
            SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element)
        }
        let finish = "A tall glass with a striped straw."
        for ending in [finish, "No cranberries, leave them out.", "A glass without cranberry.",
                       "The sugar is optional.", "A cup with 8 ml cranberry syrup instead."] {
            let parts = ["Recipe title, Cranberry Tea.", "Whisk 14 ml cranberry syrup with 10 ml water.",
                         "Pour 150 ml tea. Stir in the cranberry mixture.", ending]
            let hints = parts.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element) }
            var result = SocialFindings()
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                   descriptions: hints, slides: photos)
            if ending == finish {
                let draft = try #require(result.recipes.first)
                #expect(draft.drink.items.map(\.amount) == [14, 10, 150])
                #expect(draft.drink.steps.last == "Stir in the cranberry mixture.")
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(result.recipes.isEmpty, "\(ending)")
            }
        }
    }

    @Test func aStepLabelMayRepeatANumberInWordsOnlyIfAllNumbersAgree() throws {
        for middle in ["Step Two", "Step Two · 02", "Step 02 / 3", "Step 2 of 3",
                       "Step One · 02", "Step Three", "Step 2 of 4", "Step 1 / 3"] {
            let photos = ["Lychee Tea", "Step one", middle, "Step three 03"].enumerated().map {
                SocialEvidence(kind: .slide, position: 1 + $0.offset, text: $0.element)
            }
            let descriptions = ["Lychee Tea recipe", "Pour 120 ml green tea.", "Add 22 ml lychee juice.", "Stir slowly."]
                .enumerated().map { SocialEvidence(kind: .frame, position: 1 + $0.offset, text: $0.element) }
            var result = SocialFindings()
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                   descriptions: descriptions, slides: photos)
            if ["Step Two", "Step Two · 02", "Step 02 / 3", "Step 2 of 3"].contains(middle) {
                let draft = try #require(result.recipes.first, "\(middle)")
                #expect(draft.drink.name == "Lychee Tea")
                #expect(draft.drink.items.map(\.amount) == [120, 22])
                #expect(!draft.isCompleteForSocialSave)
            } else {
                #expect(result.recipes.isEmpty, "\(middle)")
            }
        }
    }

    @Test func aShopOnThePhotoAndARecipeInItsDescriptionBothReachReview() throws {
        let source = "https://www.tiktok.com/@generated/photo/970023"
        let pin = SocialEvidence(kind: .slide, position: 1, text: "Cafe: Pollen Coffee, Brackenvale")
        let card = SocialEvidence(kind: .frame, position: 1, text: """
            Clover Latte
            26 ml espresso
            123 ml oat milk
            Stir the espresso into the oat milk.
            """)
        var result = SocialReader.read(source: source, caption: "", supplemental: [pin])
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "", descriptions: [card])
        #expect(result.cafes.map(\.name) == ["Pollen Coffee"])
        #expect(result.cafes.first?.requiresLocationConfirmation == true)
        #expect(result.recipes.map(\.drink.name) == ["Clover Latte"])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.items.map(\.name) == ["espresso", "oat milk"])
        #expect(draft.drink.steps == ["Stir the espresso into the oat milk."])
        #expect(!draft.warnings.isEmpty)
        var ticket = SocialTicket(owner: "guest", source: source, findings: result)
        ticket.confirm(.whenReady)
        ticket.minimize()
        #expect(ticket.valid && ticket.selectedIDs.isEmpty && ticket.readyIDs(automatic: true).isEmpty)
    }

    @Test func separatePhotoDescriptionsCannotSupplyEachOthersIngredientsOrMethods() {
        let source = "https://www.tiktok.com/@generated/photo/970024"
        let partial = SocialEvidence(kind: .frame, position: 1, text: "Clover Latte\n26 ml espresso")
        let recipe = "Pear Tea\n7 g black tea\n180 ml pear juice\nSteep the tea in the pear juice."
        let full = SocialEvidence(kind: .frame, position: 2, text: recipe)
        let repeatCard = SocialEvidence(kind: .frame, position: 3, text: recipe.uppercased())
        var result = SocialFindings()
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                               descriptions: [partial, full, repeatCard])
        #expect(result.recipes.map(\.drink.name) == ["Pear Tea"])
        #expect(result.recipes.first?.drink.items.map(\.name) == ["black tea", "pear juice"])
        #expect(result.recipes.first?.isCompleteForSocialSave == false)
    }

    @Test func aCompleteAlbumCaptionAndADifferentCardRemainIndependent() {
        let source = "https://www.tiktok.com/@generated/photo/970025"
        let caption = "Clover Latte\n26 ml espresso\n123 ml oat milk\nStir the espresso into the oat milk."
        let page = SocialEvidence(kind: .slide, position: 1, text: """
            Pear Tea
            7 g black tea
            180 ml pear juice
            Steep the tea in the pear juice.
            """)
        let duplicate = SocialEvidence(kind: .frame, position: 1,
                                       text: caption.replacingOccurrences(of: "Clover", with: "Iced Clover"))
        var result = SocialReader.read(source: source, caption: caption, supplemental: [page])
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: caption, descriptions: [duplicate])
        #expect(result.recipes.map(\.drink.name) == ["Pear Tea", "Clover Latte"])
        #expect(result.recipes.map(\.drink.steps) == [["Steep the tea in the pear juice."], ["Stir the espresso into the oat milk."]])
        #expect(result.recipes.allSatisfy { $0.multipleFromPost == true && !$0.isCompleteForSocialSave })
        #expect(result.captionRecipe == nil && result.draftSource == nil)
    }

    @Test func scaledCopiesStayTogetherButDistinctAmountsAndMethodsCanIdentifyAnotherDrink() {
        let source = "https://www.tiktok.com/@generated/photo/970026"
        let card = SocialEvidence(kind: .slide, position: 1,
                                  text: "Fog Latte\n32 ml espresso\n160 ml milk\nSteam the milk and pour.")
        var result = SocialReader.read(source: source, caption: "", supplemental: [card])
        let scaled = SocialEvidence(kind: .frame, position: 1,
                                    text: "Morning Latte\n80 ml milk\n16 ml espresso\nStir in the warm milk.")
        let separate = SocialEvidence(kind: .frame, position: 2,
                                      text: "Ribbon Cortado\n51 ml milk\n49 ml espresso\nStir the espresso into warm milk.")
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                               descriptions: [scaled, separate])
        #expect(result.recipes.map(\.drink.name) == ["Fog Latte", "Ribbon Cortado"])
        #expect(result.recipes.last?.drink.items.map(\.amount) == [51, 49])
        #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
    }

    @Test func aContradictionCannotReplaceACompleteIngredientListOrMethod() throws {
        let source = "https://www.tiktok.com/@generated/photo/212013"
        let text = "Alpine Tea\n200 ml tea\n8 ml honey\nStir until dissolved."
        let page = SocialEvidence(kind: .slide, position: 3, text: text)
        let initial = SocialReader.read(source: source, caption: "", supplemental: [page])
        for alternate in [
            text.replacingOccurrences(of: "honey", with: "lime"),
            text.replacingOccurrences(of: "Stir until dissolved.", with: "Shake with crushed ice."),
            text + "\nPour over ice.", "Recipe for Maple Matcha"
        ] {
            var result = initial
            let prior = try #require(result.recipes.first)
            result.recipes[0].warnings = []
            result.captionRecipe = prior.id
            let description = SocialEvidence(kind: .frame, position: 3, text: alternate)
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                    descriptions: [description], slides: [page])
            #expect(result.recipes.count == 1 && result.recipes.first?.drink == prior.drink)
            #expect(result.captionRecipe == nil && result.draftSource == nil)
            #expect(result.recipes.first?.warnings.isEmpty == false)
            var ticket = SocialTicket(owner: "guest", source: source, findings: result)
            ticket.confirm(.whenReady)
            #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.selectedIDs.isEmpty)
        }
    }

    @Test func theSameBaseDoseCanAppearOnTwoDistinctPages() {
        let source = "https://www.tiktok.com/@generated/photo/212014"
        let main = SocialEvidence(kind: .slide, position: 1,
                                  text: "Haze Latte\n22 ml espresso\n150 ml milk\nStir until smooth.")
        for index in [1, 3] {
            let alt = SocialEvidence(kind: .frame, position: index,
                                     text: "Sky Cortado\n22 ml espresso\n45 ml milk\nSteam the milk first.")
            var result = SocialReader.read(source: source, caption: "", supplemental: [main])
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                    descriptions: [alt], slides: [main])
            #expect(result.recipes.map(\.drink.name) == (index == 1 ? ["Haze Latte"] : ["Haze Latte", "Sky Cortado"]))
            #expect(result.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        }
    }

    @Test func aCompleteLaterPageKeepsItsOwnLinksWhenAnotherCardDisagrees() throws {
        let source = "https://www.tiktok.com/@generated/photo/212015"
        let text = """
            Orchard Syrup
            40 g sugar
            95 ml pear juice
            Heat until clear.
            Autumn Tea
            8 ml orchard syrup
            180 ml Earl Grey
            Stir over ice.
            """
        let card = SocialEvidence(kind: .frame, position: 4, text: text)
        var result = SocialFindings()
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "", descriptions: [card])
        let draft = try #require(result.recipes.first)
        #expect(draft.drink.name == "Autumn Tea" && draft.selected.count == 1)
        #expect(draft.drink.items.first?.componentID == draft.selected.first?.id)
        #expect(draft.drink.items.first?.amount == 8)
        #expect(draft.selected.first?.items.map(\.amount) == [40, 95])
        #expect(draft.selected.first?.steps == ["Heat until clear."])
        let other = SocialEvidence(kind: .frame, position: 5,
                                   text: text.replacingOccurrences(of: "Heat until clear.", with: "Cool overnight."))
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "", descriptions: [other])
        #expect(result.recipes.count == 1 && result.recipes.first?.drink == draft.drink)
        #expect(result.recipes.first?.selected == draft.selected)
        #expect((result.recipes.first?.warnings.count ?? 0) > draft.warnings.count)
        #expect(!draft.isCompleteForSocialSave)
    }

    @Test func aThumbnailCannotSupplyMissingEvidenceToAnAlbumDescription() {
        let source = "https://www.tiktok.com/@generated/photo/212016"
        let heading = "Breeze Cooler"
        let list = "100 ml tea\n35 ml lemonade"
        let method = "Stir well."
        for (sender, description) in [(heading, list + "\n" + method),
                                      (method, heading + "\n" + list),
                                      (heading + "\n" + list, method)] {
            let host = SocialEvidence(kind: .frame, position: 0, text: sender)
            let page = SocialEvidence(kind: .frame, position: 1, text: description)
            let combined = SocialReader.read(source: source, caption: "", supplemental: [host, page])
            let result = SocialDeviceReader.albumFallback(combined, source: source, caption: "",
                                                          descriptions: [page], host: [host])
            #expect(!result.recipes.contains { $0.hasMeasuredParts })
        }
    }

    @Test func aVisibleRecipeLabelCanContradictADescriptionOnlyOnItsOwnPage() {
        let source = "https://www.tiktok.com/@generated/photo/212017"
        let card = SocialEvidence(kind: .frame, position: 1,
                                  text: "Prairie Tea\n120 ml tea\n33 ml plum juice\nShake well.")
        let read = SocialReader.read(source: source, caption: "", supplemental: [card])
        for page in [1, 2] {
            var result = read
            let photo = SocialEvidence(kind: .slide, position: page, text: "Recipe for Rain Soda")
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                    descriptions: [card], slides: [photo])
            #expect(result.recipes.count == 1)
            #expect(result.recipes.first?.drink == read.recipes.first?.drink)
            #expect((result.recipes.first?.warnings != read.recipes.first?.warnings) == (page == 1))
        }
    }

    @Test func aLaterCardCannotReplaceAnExistingComponentChoice() {
        let source = "https://www.tiktok.com/@generated/photo/212018"
        let alt = SocialEvidence(kind: .frame, position: 1,
                                 text: "Hollow Soda\n180 ml soda\n12 ml rose syrup\nStir over ice.")
        var item = RecipePortion.parse("12 ml rose syrup")
        item.componentID = RecipePart().id
        item.savedVersionID = RecipePart().id
        let original = RecipePart(name: "Hollow Soda", items: [.parse("180 ml soda"), item])
        var result = SocialFindings()
        result.recipes = [RecipeImport(source: source, drink: original)]
        SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "", descriptions: [alt])
        #expect(result.recipes.first?.drink == original)
        #expect(result.recipes.first?.warnings.isEmpty == false)
    }

    @Test func numberedDescriptionsMustAgreeWithTheVisibleSequence() {
        let source = "https://www.tiktok.com/@generated/photo/212019"
        let labels = ["Island Tea", "Step 1", "Step 2", "Step 3"]
        let photos = labels.enumerated().map { SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element) }
        let first = "Step 1: Pour 160 ml green tea."
        let second = "Step 2: Add 12 ml peach juice."
        for parts in [[first, second], [second, first], [first, "Ruby Soda\nStep 2: Add 12 ml peach juice."]] {
            let text = parts + ["Stir well."]
            let hints = text.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset + 2, text: $0.element) }
            var result = SocialFindings()
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                    descriptions: hints, slides: photos)
            if parts == [first, second] {
                #expect(result.recipes.first?.drink.name == "Island Tea")
                #expect(result.recipes.first?.drink.items.map(\.amount) == [160, 12])
                #expect(result.recipes.first?.isCompleteForSocialSave == false)
            } else {
                #expect(result.recipes.isEmpty)
            }
        }
    }

    @Test func twoNamedSectionsNeedAnExplicitReferenceBeforeJoining() {
        let source = "https://www.tiktok.com/@generated/photo/212020"
        let labels = ["Orchard Tea", "The honey layer", "The tea layer"]
        let photos = labels.enumerated().map { SocialEvidence(kind: .slide, position: $0.offset + 1, text: $0.element) }
        for linked in [false, true] {
            let first = "Whisk 17 ml honey with 10 ml warm water."
            let last = "Pour 150 ml iced tea. " + (linked ? "Stir in that honey." : "Stir gently.")
            let hints = [first, last].enumerated().map {
                SocialEvidence(kind: .frame, position: $0.offset + 2, text: $0.element)
            }
            var result = SocialFindings()
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: "",
                                                    descriptions: hints, slides: photos)
            if linked {
                #expect(result.recipes.first?.drink.items.map(\.amount) == [17, 10, 150])
                #expect(result.recipes.first?.drink.steps.last == "Stir in that honey.")
                #expect(result.recipes.first?.isCompleteForSocialSave == false)
            } else {
                #expect(result.recipes.isEmpty)
            }
        }
    }

    @Test func aTypedAlbumTitleCanBlockAnOtherwiseReadyCaption() throws {
        let source = "https://www.tiktok.com/@generated/photo/212021"
        let caption = "Ember Latte\n25 ml espresso\n140 ml oat milk\nWhisk until frothy."
        let page = SocialEvidence(kind: .slide, position: 1, text: "Ember Latte")
        for (text, position, conflict) in [
            ("Title: River Tea", 1, true),
            ("Printed recipe title — River Tea", 1, true),
            ("Title: Ember Latte", 1, false),
            ("Photo title: River Tea", 2, false),
            ("A glass of iced tea on the table.", 1, false)
        ] {
            var result = SocialReader.read(source: source, caption: caption, supplemental: [page])
            let prior = try #require(result.recipes.first)
            #expect(prior.isCompleteForSocialSave)
            let label = SocialEvidence(kind: .frame, position: position, text: text)
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: caption,
                                                    descriptions: [label], slides: [page])
            #expect(result.recipes.count == 1 && result.recipes.first?.drink == prior.drink)
            #expect(result.recipes.first?.isCompleteForSocialSave == !conflict)
            if conflict {
                #expect(result.captionRecipe == nil && result.draftSource == nil)
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.selectedIDs.isEmpty)
            }
        }
    }

    @Test func aPartialCardCanDisputeIngredientsWithoutReplacingTheDrink() throws {
        let source = "https://www.tiktok.com/@generated/photo/212022"
        let caption = "Breeze Tea\n180 ml white tea\n15 ml peach juice\n6 ml honey\nStir well."
        let page = SocialEvidence(kind: .slide, position: 1, text: "Breeze Tea")
        for (text, conflict) in [
            ("Breeze Tea\n180 ml white tea\n15 ml lemon juice", true),
            ("Breeze Tea\n15 ml peach juice\n180 ml white tea", false),
            ("Breeze Tea\n180 ml white tea\n15 ml peach juice\n6 ml honey", false),
            ("Meadow Tea\n180 ml white tea\n15 ml lemon juice", false)
        ] {
            var result = SocialReader.read(source: source, caption: caption, supplemental: [page])
            let prior = try #require(result.recipes.first)
            #expect(prior.isCompleteForSocialSave)
            let partial = SocialEvidence(kind: .frame, position: 1, text: text)
            SocialDeviceReader.includeAlbumRecipes(in: &result, source: source, caption: caption,
                                                    descriptions: [partial], slides: [page])
            #expect(result.recipes.count == 1 && result.recipes.first?.drink == prior.drink)
            #expect(result.recipes.first?.isCompleteForSocialSave == !conflict)
            if conflict {
                #expect(result.captionRecipe == nil && result.draftSource == nil)
                var ticket = SocialTicket(owner: "guest", source: source, findings: result)
                ticket.confirm(.whenReady)
                #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.selectedIDs.isEmpty)
            }
        }
    }

    @Test func aMeasuredListAndAnIndependentShopSurviveAnUnavailableClipForReview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let caption = "Recipe: Ember Latte\nIngredients:\n95 ml oat milk\n2 tsp almond syrup"
        let label = "Garden Gate Coffee"
        let pin = "📍" + label + ", Bell River"
        let tag: Fields = ["name": label, "city": "Bell River", "category_name": "Coffee Shop"]
        let examples = [(source, try tiktok(["desc": caption]), false),
                        (source, try tiktok(["desc": pin + "\n" + caption]), true),
                        (reel, try instagram(["location": tag, "caption": ["text": caption]]), true)]
        for (url, clip, hasShop) in examples {
            let link = try #require(SocialPostLink(url))
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.timedOut) })
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(checked.stage == .details && checked.findings.incomplete && checked.signs.isEmpty)
            #expect(checked.findings.credit == clip.credit)
            #expect(checked.findings.cafes.map(\.name) == (hasShop ? [label] : []))
            #expect(checked.findings.cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
            let draft = try #require(checked.findings.recipes.first)
            #expect(checked.findings.recipes.count == 1 && draft.drink.name == "Ember Latte")
            #expect(draft.drink.items.map(\.amount) == [95, 2] && draft.drink.steps.isEmpty)
            #expect(!draft.warnings.isEmpty && draft.source == url && draft.creator == clip.credit.handle)
            var review = SocialTicket(owner: "guest", source: url, findings: checked.findings)
            review.confirm(.whenReady)
            review.minimize()
            let reopened = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(review))
            #expect(reopened.valid && reopened.findings.recipes.first?.id == draft.id)
            #expect(reopened.findings.recipes.first?.sourceText.isEmpty == true)
            #expect(reopened.selectedIDs.isEmpty && reopened.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aMissingClipCannotPromoteASingleMeasureOrSuppressedRecipe() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "Ruby Tea\n130 ml tea\n1 tbsp cherry juice"
        for text in ["Rose Tea\n1 tsp sugar", "Green Tea\n2 g tea\n2 g tea",
                     "Salted Tea\n100 ml milk\n20 mg sodium", "Order now\n" + caption,
                     "Velvet Latte\n110 ml milk\n7 ml tincture", "Berry Tea\n1 tsp yeast\n5 g paper",
                     "Twilight Coffee\n110 ml kettle\n20 g whisk", "Sunrise Mocha\n1 tsp sugar\n5 g coupon",
                     "Tea Scrub\n1 tsp sugar\n2 tsp coconut oil", caption + "\n2 tsp dish soap"] {
            let clip = try tiktok(["desc": text])
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.timedOut) })
            do {
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                #expect(result.findings.isEmpty)
            } catch let error as URLError { #expect(error.code == .timedOut) }
        }
        let tag: Fields = ["name": "Chisel Coffee", "city": "Bramble", "ttTypeNameTiny": "Cafe"]
        let mixed = try tiktok(["desc": caption, "poi": tag])
        for blockRecipes in [true, false] {
            let reader = SocialDeviceReader(load: { _ in mixed },
                                            senderRejections: .init(recipes: blockRecipes, cafes: !blockRecipes),
                                            inspect: { _ in throw RecipeImportError.unavailable })
            let checked = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(checked.findings.recipes.isEmpty == blockRecipes)
            #expect(checked.findings.cafes.isEmpty != blockRecipes)
        }
    }

    @Test func anUnfinishedListRetainsTheFirstConnectionRetryAndVerifiedIdentity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "Saffron Latte\n105 ml milk\n1 tsp saffron syrup"])
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
        ticket.requestPreview()
        ticket.readOnDevice = true
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.networkConnectionLost) })
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true,
                                      attempt: ticket)
            Issue.record("An incomplete list consumed the connection retry")
        } catch { ticket.interruptRead(error) }
        #expect(ticket.valid && ticket.waitingForConnection && ticket.findings.credit == clip.credit)
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true,
                                          matching: clip.credit, attempt: ticket)
        #expect(final.stage == .details && final.findings.incomplete)
        ticket.finishPost(final.findings, rejected: final.rejected)
        ticket.minimize()
        #expect(ticket.valid && ticket.findings.credit == clip.credit && ticket.media == nil)
        #expect(ticket.findings.recipes.count == 1 && ticket.readyIDs(automatic: true).isEmpty)
        let cancelled = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.cancelled) })
        do {
            _ = try await cancelled.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            Issue.record("Cancellation produced a review")
        } catch let error as URLError { #expect(error.code == .cancelled) }
        let changed = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw RecipeImportError.changedAccount })
        do {
            _ = try await changed.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            Issue.record("A failed owner check produced a review")
        } catch RecipeImportError.changedAccount { }
        let other = try #require(SocialPreviewCredit(request: link, original: source, resolved: post + "0"))
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, matching: other)
            Issue.record("An unfinished list overrode an existing bookmark identity")
        } catch RecipeImportError.unreadable { }
    }

    @Test func aCorroboratedDistrictStillRefinesASingleRowWithoutVideo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let name = "Wicker Arch Coffee"
        let caption = "📍" + name + ", Briarbank"
        let clip = try tiktok(["desc": caption, "altText": "📍" + name + ", Tin Hill, Briarbank"])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw RecipeImportError.unavailable })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let initial = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let row = try #require(initial.findings.cafes.first)
        #expect(first.stage == .caption && row.area.isEmpty)
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, matching: clip.credit)
        #expect(final.stage == .details && final.findings.incomplete)
        var visible = initial
        visible.checkVideo(final, against: initial)
        let shop = try #require(visible.findings.cafes.first)
        #expect(visible.findings.cafes.count == 1 && shop.id == row.id && shop.name == name)
        #expect(shop.area == "Tin Hill" && shop.city == "Briarbank" && shop.chosen == nil)
        visible.confirm(.whenReady)
        #expect(visible.readyIDs(automatic: true).isEmpty)
        let elsewhere = try tiktok(["desc": caption, "altText": "📍" + name + ", Juniper Wood, Blue Peak"])
        let other = SocialDeviceReader(load: { _ in elsewhere }, inspect: { _ in throw RecipeImportError.unavailable })
        let result = try await other.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        // A distinct pin can describe a different branch. It cannot
        // reassign the first shop or supply its neighborhood.
        let local = result.findings.cafes.filter { $0.city == row.city }
        #expect(local.map(\.query) == [row.query])
        #expect(result.findings.cafes.allSatisfy {
            $0.chosen == nil && ($0.area.isEmpty || ($0.city == "Blue Peak" && $0.area == "Juniper Wood"))
        })
    }

    @Test func aVerifiedTimedAdditionIsReviewOnlyWhenTheMovieIsUnavailable() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let card = "Recipe for Citrus Syrup:\n- 1 cup water\n- 1 cup sugar\nHeat then let it cool.\n- 1 tsp lemon extract"
        var payload = try tiktok(["desc": card])
        payload.subtitles = payload.movie
        let clip = payload
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
            [.init(kind: .speech, position: 12, text: "Once cool, add one teaspoon of lemon extract.")]
        }, inspect: { _ in throw RecipeImportError.unavailable })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        let initial = SocialTicket(owner: "guest", source: source, findings: first.findings)
        let before = try #require(initial.captionForConfirmation)
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true,
                                          matching: clip.credit, attempt: initial)
        #expect(final.stage == .details && final.findings.incomplete && final.signs.isEmpty)
        let recipe = try #require(final.findings.recipes.first)
        #expect(recipe.drink.steps.count == 2 && recipe.drink.steps.last == "Once cool, add lemon extract.")
        var live = initial
        live.checkVideo(final, against: initial)
        #expect(live.findings.recipes.first?.id == before.id)
        #expect(live.findings.recipes.first?.drink.steps == recipe.drink.steps && live.findings.incomplete)
        #expect(live.captionForConfirmation == nil)
        var queued = initial
        queued.saveWhenReady(continuing: initial)
        queued.finishPost(final.findings, rejected: final.rejected)
        queued.minimize()
        #expect(queued.valid && queued.findings.recipes.first?.drink.steps == recipe.drink.steps)
        #expect(queued.findings.incomplete && queued.readyIDs(automatic: true).isEmpty)
        var edited = initial
        edited.findings.recipes[0].drink.steps = ["Stir by hand."]
        edited.checkVideo(final, against: initial)
        #expect(edited.findings.recipes.first?.drink.steps == ["Stir by hand."])
        var skipped = initial
        skipped.excluded.insert(before.id)
        skipped.checkVideo(final, against: initial)
        #expect(skipped.findings.recipes.first?.drink.steps == before.drink.steps)
        var approved = initial
        approved.confirmCaption(before.id, checking: before)
        approved.readOnDevice = true
        approved.finishConfirmedVideo(final)
        #expect(approved.findings.recipes.first?.drink.steps == before.drink.steps)
        #expect(approved.action == .review && approved.readyIDs(automatic: true).isEmpty)
        for change in 0..<3 {
            var altered = final.findings
            if change == 0 { altered.incomplete = false }
            if change == 1 { altered.recipes[0].creator = "@somebody" }
            if change == 2 { altered.recipes[0].drink.items[0].amount = 100 }
            var untouched = initial
            untouched.checkVideo(.init(findings: altered, stage: .details), against: initial)
            #expect(untouched.findings.recipes.first?.drink.steps == before.drink.steps)
        }
    }

    @Test @MainActor func verifiedDescriptionVetoesPrecedeBothDirectorySearchAndPreview() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let tag = ["name": "Ash Quill", "city": "Dewford"]
        let caption = "Coffee this morning.\n📍Ash Quill, Dewford"
        let match = SocialMapPlace(id: "local", name: "Ash Quill", address: "11 Bean Way, Dewford",
                                   latitude: 43, longitude: -78, coffeeCategory: true)
        for warning in ["Our window seats.", "Do not share my address.", "An imaginary cafe.",
                        String(repeating: "Bright. ", count: 120) + "The location is private.",
                        String(repeating: "x", count: 2049)] {
            let blocked = warning != "Our window seats."
            let short = try tiktok(["desc": caption, "poi": tag, "altText": warning])
            let both = try tiktok(["desc": caption, "poi": tag, "altText": warning,
                                   "video": ["duration": 30, "playAddr": movie, "altText": "An open window."]])
            let video = try instagram(["caption": ["text": caption], "location": tag, "accessibility_caption": warning])
            let retained = warning.utf8.count > 2048 ? nil : warning
            #expect(short.accessibilityText == retained && video.accessibilityText == retained)
            #expect(both.accessibilityText == "An open window." && both.additionalDescription == retained)
            for (url, clip) in [(source, short), (reel, video), (source, both)] {
                let link = try #require(SocialPostLink(url))
                #expect(clip.venueToCheck?.name == match.name && clip.movie != nil)
                #expect(clip.missingDescription == (retained == nil))
                var queries = [String]()
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: {
                    queries.append($0)
                    return [match]
                }, inspect: { _ in .init(evidence: [.init(kind: .frame, position: 2, text: caption)], framesDecoded: 3) })
                for last in [false, true] {
                    let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: last)
                    #expect(result.rejected.cafes == blocked)
                    if blocked {
                        #expect(result.findings.cafes.isEmpty && result.stage != .caption)
                        #expect(queries.isEmpty)
                    } else {
                        #expect(queries == ["Ash Quill, Dewford"])
                        #expect(result.findings.cafes.map(\.name) == [match.name])
                    }
                }
            }
        }
    }

    @Test @MainActor func aLaterSlideCanVetoAPageTagBeforeAnyPhotoArrives() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let tag = ["name": "Blue Rivet", "city": "Bramley"]
        let caption = "Coffee break\n📍Blue Rivet, Bramley\nPeach Latte\n130 ml milk\n1 tbsp peach syrup\nStir together."
        let first: Fields = ["imageURL": ["urlList": [image]]]
        let second: Fields = ["imageURL": ["urlList": [image]], "alt_text": "Never post our location."]
        let album = try tiktok(["desc": caption, "poi": tag, "imagePost": ["images": [first, second]]], photo: true)
        #expect(album.venueToCheck?.name == "Blue Rivet" && album.album?.altText(at: 1) != nil)
        var queries = [String]()
        let reader = SocialDeviceReader(load: { _ in album }, searchVenue: { queries.append($0); return [] },
                                        inspect: { _ in throw RecipeImportError.unavailable })
        let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(queries.isEmpty && result.rejected.cafes && !result.rejected.recipes)
        #expect(result.findings.cafes.isEmpty && result.stage == .details)
        #expect(result.findings.recipes.map { $0.drink.name } == ["Peach Latte"])
    }

    @Test @MainActor func repeatedAlbumTextCannotHideAnotherSlideDescription() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let title = "Morning walk"
        let caption = "📍Blue Rivet, Bramley\nPear Tea\n150 ml tea\n10 ml pear juice\nStir over ice."
        let tag = ["name": "Blue Rivet", "city": "Bramley"]
        let first: Fields = ["imageURL": ["urlList": [image]]]
        for repeated in [title, caption, title + "\n" + caption] {
            for other in ["Never post our location.", String(repeating: "x", count: 2049)] {
                for (a, b) in [(repeated, other), (other, repeated)] {
                    let slide: Fields = ["imageURL": ["urlList": [image]], "altText": a, "alt_text": b]
                    let album = try tiktok(["desc": caption, "poi": tag,
                                            "imagePost": ["title": title, "images": [first, slide]]], photo: true)
                    let oversized = other.utf8.count > 2048
                    #expect(album.missingDescription == oversized)
                    #expect(album.album?.altText(at: 1) == (oversized ? nil : other))
                    var queries = [String]()
                    let reader = SocialDeviceReader(load: { _ in album },
                        searchVenue: { queries.append($0); return [] },
                        inspect: { _ in throw RecipeImportError.unavailable })
                    let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                    #expect(queries.isEmpty && result.rejected.cafes && result.findings.cafes.isEmpty)
                    #expect(result.findings.recipes.count == 1)
                }
            }
        }
    }

    @Test @MainActor func anInterruptedVenueCheckCannotContinueReadingMediaOrSendAnotherQuery() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "Coffee break.\n📍Ash Quill, Dewford"
        let post = try tiktok(["desc": caption, "poi": ["name": "Ash Quill", "city": "Dewford"]])
        let errors: [Error] = [URLError(.cancelled), CancellationError(), RecipeImportError.changedAccount]
        for error in errors {
            var queries = [String]()
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { queries.append($0); throw error },
                inspect: { _ in
                    Issue.record("An interrupted search started a movie transfer")
                    return .init(framesDecoded: 1)
                })
            do {
                _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                Issue.record("An interrupted search supplied results")
            } catch is CancellationError { }
            catch let failure as URLError where failure.code == .cancelled { }
            catch RecipeImportError.changedAccount { }
            #expect(queries == ["Ash Quill, Dewford"])
        }
    }

    @Test @MainActor func warningsSurviveMediaReductionWithoutBringingInTheDiscardedText() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Blue Vellum Coffee"
        let city = "Larkhaven"
        let match = SocialMapPlace(id: "local", name: name, address: "3 Bay Road, \(city)",
                                   latitude: 43, longitude: -78, coffeeCategory: true, locality: city)
        let caption = "Coffee in \(city)."
        let visit = "We stopped by \(name) in \(city)."
        let sign = SocialEvidence(kind: .frame, position: 1, text: name)
        let long = String(repeating: "Small windows. ", count: 76)
        let notice = long + "Do not share my location."
        let stop = try tiktok(["desc": caption, "poi": ["name": city, "ttTypeNameTiny": "City"]])
        let clip = try instagram(["caption": ["text": caption], "location": ["name": city, "city": city]])
        for (url, story) in [(source, stop), (reel, clip)] {
            for channel in ["speech", "frame", "cover", "failed", "control"] {
                var calls = [String]()
                let clue = SocialEvidence(kind: .speech, position: 2, text: visit)
                let warning = SocialEvidence(kind: channel == "frame" ? .frame : .speech, position: 8, text: notice)
                let items = [sign, clue] + (["cover", "control"].contains(channel) ? [] : [warning])
                var post = story
                if channel == "cover" { post.cover = URL(string: url == source ? movie : igMovie) }
                let fixture = post
                let reader = SocialDeviceReader(load: { _ in fixture }, cover: { _ in channel == "cover" ? notice : nil },
                    searchVenue: { calls.append($0); return [match] },
                    inspect: { _ in .init(evidence: items, framesDecoded: channel == "failed" ? 0 : 9) })
                let result = try await reader.read(#require(SocialPostLink(url)), owner: "guest", inbox: inbox, finalOnly: true)
                if channel == "control" {
                    #expect(!result.rejected.cafes && result.findings.cafes.map(\.name) == [name])
                    #expect(!calls.isEmpty)
                } else {
                    #expect(result.rejected.cafes && result.findings.cafes.isEmpty, "\(channel)")
                    #expect(calls.isEmpty, "\(channel)")
                }
            }
        }
        let recipe = try tiktok(["desc": text])
        let link = try #require(SocialPostLink(source))
        for message in ["Do not drink this.", "For external use only.", "Do not share my address."] {
            let speech = SocialEvidence(kind: .speech, position: 1, text: long + message)
            let reader = SocialDeviceReader(load: { _ in recipe }, inspect: { _ in
                .init(evidence: [speech], framesDecoded: 5)
            })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(!first.findings.recipes.isEmpty)
            let last = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let address = message.contains("address")
            #expect(last.rejected.recipes == !address && last.rejected.cafes == address)
            #expect(last.findings.recipes.isEmpty == !address)
        }
    }

    @Test func anEarlierChannelCannotCrowdOutTheOnlyNegativeNotice() {
        let menu = (0..<SocialEvidence.blockLimit).map { SocialEvidence(kind: .frame, position: $0, text: "Menu \($0)") }
        let warning = SocialEvidence(kind: .speech, position: 400, text: "Please do not share my address. Not for consumption.")
        let veto = SocialReader.rejections("A local walk.", menu + [warning])
        #expect(veto.cafes && veto.recipes)
        #expect(SocialReader.rejections("A local walk.", menu).isEmpty)
        let excessive = SocialReader.rejections("", Array(repeating: warning, count: 2049))
        #expect(excessive.cafes && excessive.recipes)
    }

    @Test func aLateSpeechNoticeDoesNotExpandTheTranscriptOrTheAttachmentRoute() {
        var speech = SocialMovieReader.Transcript()
        speech.receive(String(repeating: "x", count: RecipeReader.limit), final: true, start: 0, limit: 60)
        speech.receive("Do not share my location.", final: true, start: 23, limit: 60)
        speech.receive("Do not drink this.", final: true, start: 31, limit: 60)
        var film = SocialMovieReader.Result(framesDecoded: 2)
        var file = film
        film.incorporate(speech, publicPost: true)
        file.incorporate(speech, publicPost: false)
        #expect(film.incomplete && film.evidence.count == 1)
        #expect(film.notices.cafes && film.notices.recipes)
        #expect(file.incomplete && file.evidence.isEmpty && file.notices.isEmpty)
        #expect(film.evidence.first?.text.utf8.count == RecipeReader.limit)
    }

    @Test func noticesAreCheckedBeforeInterfaceLabelsAndTrimmingButNeverBecomeAClue() {
        let discarded = "Follow for more. Never show my address.\nRecipe in caption. External use only."
        let seen = SocialPostEvidence(caption: "Morning.", media: [
            .init(kind: .frame, position: 0, text: discarded)
        ], cues: [])
        #expect(seen.notices.cafes && seen.notices.recipes && seen.blocks.isEmpty)
        let line = String(repeating: "More details. ", count: 76) + "Shop: Cottonwood Cafe in Nutmeg Bay."
        let positive = SocialPostEvidence(caption: "", media: [], cues: [], cover: line)
        #expect(positive.truncated && positive.blocks.isEmpty && positive.notices.isEmpty)
    }

    @Test @MainActor func aDescriptionCannotOpenACityOrTourSearchAfterAVeto() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 290, "LanguageCodeName": "en"]
        let tag = ["name": "Fairvale", "ttTypeNameTiny": "City"]
        for caption in ["Cafe Sunbeam #coffee", "📍Fern Coffee, Fairvale", "Three cafes around town.",
                        "We stopped at Cove Coffee in Fairvale."] {
            if caption.hasPrefix("We stopped") {
                #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: [])?.name == "Cove Coffee")
            }
            let clip = try tiktok(["desc": caption, "poi": tag,
                                   "video": ["duration": 90, "playAddr": movie, "subtitleInfos": [track],
                                             "altText": "Please don't publish the address."]])
            var queries = [String]()
            let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in [
                .init(kind: .speech, position: 10, text: "My favorite is Lake Glass."),
                .init(kind: .speech, position: 34, text: "Our last stop is Aria Rose.")
            ] }, searchVenue: { query in queries.append(query); return [] },
               inspect: { _ in .init(evidence: [], framesDecoded: 10) })
            let reading = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(queries.isEmpty && reading.findings.cafes.isEmpty && reading.rejected.cafes, "\(caption)")
        }
    }

    @Test @MainActor func earlyDescriptionChecksNeverSupplyAPositiveResultOrEraseAnIndependentDrink() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let caption = "Ginger Latte\n120 ml milk\n1 tsp ginger syrup\nStir the syrup into the milk."
        for detail in ["Never share our address.", "📍Jasper Coffee, Fernlake", "Add 2 ml dish soap."] {
            let clip = try instagram(["caption": ["text": caption], "accessibility_caption": detail])
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 1) })
            let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(first.findings.cafes.isEmpty)
            if detail.contains("soap") {
                #expect(first.rejected.recipes && first.findings.recipes.isEmpty)
            } else {
                #expect(first.stage == .caption && first.findings.recipes.map { $0.drink.name } == ["Ginger Latte"])
                #expect(first.rejected.cafes == detail.contains("address"))
                let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(final.findings.recipes.map { $0.drink.name } == ["Ginger Latte"])
                #expect(final.findings.cafes.map(\.name) == (detail.hasPrefix("📍") ? ["Jasper Coffee"] : []))
            }
        }
    }

    @Test @MainActor func aVenueWarningCannotDelayAnUnrelatedTimedDrink() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 290, "LanguageCodeName": "en"]
        let clip = try tiktok(["desc": "My afternoon drink.", "altText": "Do not publish this location.",
                               "video": ["duration": 55, "playAddr": movie, "subtitleInfos": [track]]])
        let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
            [.init(kind: .speech, position: 3,
                   text: "Let's make a pear latte. Combine 140 ml milk and 15 ml pear syrup. Pour over ice.")]
        }, searchVenue: { _ in Issue.record("A location was shared"); return [] },
           inspect: { _ in .init(framesDecoded: 1) })
        let first = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(first.stage == .caption && first.rejected.cafes && !first.rejected.recipes)
        #expect(first.findings.cafes.isEmpty && first.findings.recipes.first?.drink.name.ingredientKey == "pear latte")
        #expect(first.findings.awaitingMedia == true && first.findings.captionRecipe == nil)
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func aNamedVisitCanBeTheSubjectOrObjectOfAReview() throws {
        for (name, comment) in [
            ("Trelliswell Coffee", "Have you been to Trelliswell Coffee in Pinebank?"),
            ("Trelliswell Coffee", "Trelliswell Coffee just opened in Pinebank."),
            ("Trelliswell Coffee", "If you're in Pinebank, head to Trelliswell Coffee for a flat white."),
            ("Trelliswell Coffee", "The best latte in Pinebank comes from Trelliswell Coffee."),
            ("Marigold Loom", "We found Marigold Loom, a coffee shop in Pinebank."),
            ("Marigold Loom", "We visited a cafe called Marigold Loom in Pinebank."),
            ("Cedarwing Coffee Co", "We stopped at Cedarwing Coffee Co. in Pinebank before our train.")
        ] {
            let spoken = SocialEvidence(kind: .speech, position: 4, text: comment)
            for written in [true, false] {
                let shop = try #require(SocialCafeTag.locationClue(nil, caption: written ? comment : "Cafe review",
                    evidence: written ? [] : [spoken], introductionOnly: true), "\(comment)")
                #expect(shop.directoryQuery?.placeWords == "\(name) Pinebank".placeWords)
                #expect(shop.requiresLocationConfirmation == true && shop.selectedID == nil && shop.tag?.cityOnly == true)
            }
        }
    }

    @MainActor @Test func captionNamesWithoutCafeWordsStillRequireExactLocalBranches() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let name = "Cobalt Sails", town = "Oak Fjord"
        let local = SocialMapPlace(id: "a", name: name, address: "8 Sand Lane, Oak Fjord",
                                   latitude: 32, longitude: -114, coffeeCategory: true, locality: town)
        var second = local, wrong = local, restaurant = local, fuzzy = local
        second.id = "b"
        second.address = "5 Boat Ave, Oak Fjord"
        wrong.id = "c"
        wrong.address = "7 Broad St, Lakeport"
        wrong.locality = "Lakeport"
        restaurant.id = "d"
        restaurant.coffeeCategory = false
        fuzzy.id = "e"
        fuzzy.name += " Resort"
        let invalid = [restaurant, wrong, fuzzy]
        for (n, caption) in ["Cobalt Sails in Oak Fjord is my favorite cafe!",
                             "Cafe review: Cobalt Sails, Oak Fjord",
                             "Our favourite coffee shop in Oak Fjord — Cobalt Sails",
                             "Cobalt Sails, Oak Fjord — espresso bar review"].enumerated() {
            let item = try n.isMultiple(of: 2) ? tiktok(["desc": caption]) : instagram(["caption": ["text": caption]])
            let link = try #require(SocialPostLink(n.isMultiple(of: 2) ? source : reel))
            for hits in [invalid, invalid + [local], invalid + [local, second]] {
                var requests = [String]()
                let reader = SocialDeviceReader(load: { _ in item }, searchVenue: { query in
                    requests.append(query)
                    return hits
                }, inspect: { _ in .init(framesDecoded: 4) })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(requests == ["Cobalt Sails, Oak Fjord"], "\(caption)")
                let matched = Array(hits.dropFirst(invalid.count))
                #expect(read.findings.cafes.count == (matched.isEmpty ? 0 : 1))
                if let cafe = read.findings.cafes.first {
                    #expect(cafe.name == name && cafe.city == town && cafe.choices == matched)
                    #expect(cafe.requiresLocationConfirmation == true && cafe.chosen == nil)
                    if matched.count > 1 { #expect(cafe.taggedMatch == nil) }
                }
            }
        }
    }

    @Test func unrelatedTitlesCannotSupplyAnAutomaticCafeQuery() {
        for caption in ["Cobalt Sails in Oak Fjord. I had a great latte.",
                        "Cobalt Sails in Oak Fjord is my favorite coffee blend.",
                        "Cafe review: @CobaltSails in Oak Fjord", "Cafe review: My Home, Oak Fjord",
                        "Cafe review: Sister Naomi, Oak Fjord", "Cafe review: Maple Syrup, Oak Fjord",
                        "Cafe review: Copper Grinder, Oak Fjord", "Cafe review: Island Park, Oak Fjord",
                        "Cafe review: Maple Latte, Oak Fjord", "Cafe review: Cobalt Sails, Open Daily",
                        "Sponsored by Cobalt Sails in Oak Fjord. Great cafes!",
                        "Cafe review: Cobalt Sails, Oak Fjord\nPaid partnership",
                        "Cafe review: Cobalt Sails, Oak Fjord\nCafe review: Moss Prism, Oak Fjord",
                        "Cafe review: Cobalt Sails, Oak Fjord\nDo not share my location."] {
            #expect(SocialCafeTag.locationClue(nil, caption: caption, evidence: []) == nil, "\(caption)")
        }
        let mismatch = "Cafe review: Cobalt Sails, Oak Fjord"
        #expect(SocialCafeTag.locationClue("Lakeport", caption: mismatch, evidence: []) == nil)
    }

    @Test func aCompactCaptionCanNameTheTownOnEitherSideOfTheTitle() throws {
        let name = "Windloom Cafe"
        for written in ["\(name)\nBirchfield", "Birchfield\n\(name)", "☕ \(name) ☕\nBirchfield, VA",
                        "📍 Birchfield\n\(name)", "Cafe: \(name)\nCity: Birchfield", "\(name) (Birchfield)"] {
            let item = try tiktok(["desc": written])
            var result = SocialReader.read(source: source, caption: written)
            SocialVenueTimeline.refine(&result, post: item, evidence: [])
            #expect(result.cafes.map(\.query) == ["\(name), Birchfield"], "\(written)")
            #expect(result.cafes.allSatisfy { $0.requiresLocationConfirmation == true && $0.chosen == nil })
        }
        for other in ["Open Daily", "Vanilla Latte", "Cafe Menu", "Order Online", "My House", "Linen Road",
                      "contact@example.org", "555-015-1234", "\nBirchfield", "📍Other Cafe"] {
            let item = try tiktok(["desc": "\(name)\n\(other)"])
            var result = SocialFindings()
            SocialVenueTimeline.refine(&result, post: item, evidence: [])
            #expect(result.cafes.isEmpty, "\(other)")
        }
    }

    @Test func aPlaceSlateCanJoinANearbyExplicitVisitOnlyThroughAnExactLocalListing() throws {
        let item = try tiktok(["desc": "My coffee review"])
        let visit = SocialEvidence(kind: .speech, position: 4, text: "We stopped at Briarmist Coffee.")
        let local = SocialMapPlace(id: "right", name: "Briarmist Coffee", address: "22 Quill Rd, Hemlock Bay",
                                   latitude: 42, longitude: -74, coffeeCategory: true, locality: "Hemlock Bay")
        var wrong = local
        wrong.id = "wrong"
        wrong.locality = "Pasture End"
        wrong.address = "22 Quill Rd, Pasture End"
        for (text, time, accepted) in [("📍 Hemlock Bay", 6, true), ("Hemlock Bay, VT", 2, true),
                                        ("City: Hemlock Bay", 4, true), ("📍 Hemlock Bay", 40, false),
                                        ("Hemlock Bay", 3, false), ("📍 Quill Road", 3, false),
                                        ("📍 My House", 3, false), ("@HemlockBay", 3, false)] {
            let slate = SocialEvidence(kind: .frame, position: time, text: text)
            let evidence = SocialPostEvidence(caption: item.caption, media: [slate, visit], cues: [])
            let clues = SocialVenueTimeline.candidates(item, evidence)
            #expect(clues.compactMap { $0.clue.directoryQuery } == (accepted ? ["Briarmist Coffee, Hemlock Bay"] : []), "\(text)")
            #expect(clues.compactMap { $0.checked([wrong]) }.isEmpty && clues.compactMap { $0.checked(nil) }.isEmpty)
            let shops = clues.compactMap { $0.checked([wrong, local]) }
            #expect(shops.map(\.choices) == (accepted ? [[local]] : []))
            #expect(shops.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
        }
    }

    @Test func unnumberedStopsKeepTheirOrderAndNeverUseAHandleOrAnOpinion() throws {
        let names = ["Tarnleaf Coffee", "Slate Needle Cafe"]
        let heading = "Two coffee shops in Alderford"
        for (caption, script) in [
            (heading, ["First up is \(names[0]).", "Next up is \(names[1])."]),
            (heading, ["We checked out \(names[0]).", "Then we tried \(names[1])."]),
            (heading + "\n" + names.joined(separator: "\n"), []),
            ("Our coffee stops in Alderford are " + names.joined(separator: " and ") + ".", [])
        ] {
            let item = try tiktok(["desc": caption])
            let audio = script.enumerated().map { SocialEvidence(kind: .speech, position: $0.offset * 9, text: $0.element) }
            let content = SocialPostEvidence(caption: caption, media: audio, cues: [])
            let stops = SocialVenueTimeline.candidates(item, content)
            #expect(stops.map(\.name) == names, "\(caption) \(script)")
            #expect(stops.allSatisfy { $0.city == "Alderford" && $0.checked([]) == nil })
        }
        for words in ["We visited @Tarnleaf Coffee in Alderford.", "The best coffee in Alderford!",
                      "An ad sponsored by Tarnleaf Coffee in Alderford.", "I never went to Tarnleaf Coffee in Alderford.",
                      "My private address is in Alderford. We visited Tarnleaf Coffee.",
                      "We visited Tarnleaf Coffee. This is a fictional cafe in Alderford.",
                      "We used to live in Alderford. We stopped at Tarnleaf Coffee.",
                      "They sell Tarnleaf Coffee beans online in Alderford.", "A rumor about Tarnleaf Coffee in Alderford."] {
            #expect(SocialCafeTag.locationClue(nil, caption: words, evidence: []) == nil, "\(words)")
        }
    }

    @Test func aRouteHeadingKeepsWrittenDistrictsForManualBranchReview() throws {
        let caption = "Coffee tour in Wrenford\nStonecap Coffee • Green Reach\nRushbank Cafe • White Hollow"
        let item = try tiktok(["desc": caption])
        var result = SocialReader.read(source: source, caption: caption)
        SocialVenueTimeline.refine(&result, post: item, evidence: [])
        #expect(result.cafes.map(\.query) == ["Stonecap Coffee, Green Reach, Wrenford",
                                            "Rushbank Cafe, White Hollow, Wrenford"])
        for var cafe in result.cafes {
            let exact = SocialMapPlace(id: "local", name: cafe.name, address: "25 Plum Rd, \(cafe.area), Wrenford",
                                       latitude: 41, longitude: -79, coffeeCategory: true, locality: "Wrenford", district: cafe.area)
            var elsewhere = exact
            elsewhere.id = "away"
            elsewhere.address = "25 Plum Rd, \(cafe.area), Firbridge"
            elsewhere.locality = "Firbridge"
            cafe.resolve([elsewhere, exact])
            #expect(cafe.choices == [exact] && cafe.chosen == nil && cafe.requiresLocationConfirmation == true)
        }
    }

    @Test func aShopTitleCannotBorrowAStreetFromAnUnrelatedScene() throws {
        let item = try tiktok(["desc": "Coffee stops in Rushglen"])
        let name = "Paper Laurel Cafe"
        let cards = [SocialEvidence(kind: .frame, position: 4, text: name),
                     SocialEvidence(kind: .frame, position: 6, text: "📍 21 Laurel Rd")]
        let right = SocialMapPlace(id: "local", name: name, address: "21 Laurel Road, Rushglen",
                                   latitude: 41, longitude: -79, coffeeCategory: true, locality: "Rushglen")
        var other = right
        other.id = "other"
        other.address = "91 Laurel Road, Rushglen"
        for (time, street) in [(6, "21 Laurel Rd"), (40, "")] {
            let label = SocialEvidence(kind: .frame, position: time, text: cards[1].text)
            let evidence = SocialPostEvidence(caption: item.caption, media: [cards[0], label], cues: [])
            let proposals = SocialVenueTimeline.candidates(item, evidence)
            #expect(proposals.compactMap { $0.clue.directoryQuery } == ["\(name), Rushglen"])
            let cafe = try #require(proposals.first?.checked([other, right]))
            #expect(cafe.tag?.street == street && cafe.chosen == nil)
            #expect(cafe.choices == (street.isEmpty ? [other, right] : [right]))
        }
    }

    @Test func noInferredQueryUsesAnOpinionAnUnrelatedTownOrAPersonalDestination() throws {
        for text in ["Coffee in Coldwater and Olive Bay.", "Coffee in Coldwater. Coffee in Olive Bay.",
                     "I work in Coldwater.", "My travel plans are to be in Coldwater.",
                     "My coffee mug in Coldwater.", "Coffee tasting notes in Coldwater.",
                     "A paid partnership in Coldwater.", "A table at Rosebud Gifts in Coldwater."] {
            let item = try tiktok(["desc": text])
            let frame = SocialEvidence(kind: .frame, position: 1, text: "Slate Cloud Cafe")
            let clues = SocialPostEvidence(caption: text, media: [frame], cues: [])
            #expect(SocialVenueTimeline.candidates(item, clues).isEmpty, "\(text)")
            #expect(SocialCafeTag.locationClue(nil, caption: text, evidence: [frame]) == nil, "\(text)")
        }
        for text in ["Morning Coffee", "Their Coffee", "Other Cafe", "Freshly Ground Coffee", "Breakfast Coffee"] {
            #expect(SocialCafeTag.locationClue(nil, caption: "Coffee in Craneford\n\(text)", evidence: []) == nil, "\(text)")
        }
        for text in ["The cafe in Clearbrook is Beautiful.", "Contact our team at Slate Cloud Cafe in Clearbrook.",
                     "My home cafe is called Slate Cloud Cafe in Clearbrook.", "We did not go to Slate Cloud Cafe in Clearbrook.",
                     "We tried Slate Cloud Cafe coffee mugs in Clearbrook.", "My sister is named Slate Cloud Cafe in Clearbrook."] {
            #expect(SocialCafeTag.locationClue(nil, caption: text, evidence: []) == nil, "\(text)")
        }
    }

    @Test func aSkippedMealIsDifferentFromASkippedVisit() {
        let stop = "Stone Quill Coffee in Meadowport"
        for words in ["We skipped lunch but stopped by \(stop).", "After skipping breakfast we visited \(stop).",
                      "We skipped dinner and went to \(stop).", "Don’t skip the pastries at \(stop)!",
                      "We stopped at \(stop) instead of eating at home.", "Instead of cooking, we visited \(stop).",
                      "We visited \(stop) (open on weekdays).", "We went to \(stop) at 9:30am.",
                      "We went to \(stop) — opens at 9.", "We stopped at \(stop) open daily."] {
            for media in [false, true] {
                let facts = media ? [SocialEvidence(kind: .frame, position: 0, text: words)] : []
                let shop = SocialCafeTag.locationClue(nil, caption: media ? "" : words, evidence: facts)
                #expect(shop?.query == "Stone Quill Coffee, Meadowport", "\(media) \(words)")
                #expect(shop?.chosen == nil)
            }
        }
        for words in ["We skipped \(stop).", "We skipped breakfast at \(stop).",
                      "We skipped dinner and never went to \(stop).", "Skip lunch at \(stop).",
                      "We brewed at home instead of going to \(stop).", "Instead of \(stop) we ate at home.",
                      "Don't skip dinner. I never visited \(stop).", "We skipped breakfast and avoided \(stop).",
                      "We skipped dinner and went to work instead of visiting \(stop).",
                      "We skipped \(stop) and went to work.", "My drink is called \(stop)."] {
            #expect(SocialCafeTag.locationClue(nil, caption: words, evidence: []) == nil, "\(words)")
        }
    }

    @Test func aScheduleCanFollowAnIntactPlaceCardButCannotSupplyThePlace() throws {
        let header = "Northwind Cafe\nMyrtleford"
        for note in ["Hours: 8am to 4pm", "Monday–Friday 7:00–17:00", "Open weekends", "Closed Tuesday.",
                     "8 AM – 4:30 PM", "9:30–15:45", "Tue–Fri 10am-4pm\nSat 9am-3pm"] {
            let words = "\(header)\n\(note)"
            let item = try tiktok(["desc": ""])
            let card = SocialEvidence(kind: .frame, position: 0, text: words)
            var result = SocialReader.read(source: source, caption: "", supplemental: [card])
            SocialVenueTimeline.refine(&result, post: item, evidence: [card])
            #expect(result.cafes.map(\.query) == ["Northwind Cafe, Myrtleford"], "\(note)")
            #expect(result.cafes.allSatisfy { $0.chosen == nil })
        }
        for words in ["Northwind Cafe\nOpen daily", "Northwind Cafe\nClosed Sundays\nHours: 8am to 4pm",
                      "\(header)\nSage Cafe", "\(header)\nCall 555 123 4567", "\(header)\nHours: Palm Bay",
                      "\(header)\nClosed permanently", "\(header)\n8 AM – 4 PM in River Hollow"] {
            let item = try tiktok(["desc": ""])
            let card = SocialEvidence(kind: .frame, position: 1, text: words)
            var result = SocialReader.read(source: source, caption: "", supplemental: [card])
            SocialVenueTimeline.refine(&result, post: item, evidence: [card])
            #expect(result.cafes.allSatisfy { $0.city.isEmpty }, "\(words)")
        }
    }

    @Test func narrationCannotPromoteAScheduleOrTwoPossibleTownsToACity() throws {
        for town in ["Open Daily", "Closed Monday", "River Point and Meadowport", "North Pier or River Point"] {
            let line = "We visited Stone Quill Coffee in \(town)."
            let narration = SocialEvidence(kind: .speech, position: 2, text: line)
            let result = SocialReader.read(source: source, caption: "", supplemental: [narration])
            #expect(result.cafes.allSatisfy { $0.city.isEmpty }, "\(line)")
        }
        let line = "We visited Stone Quill Coffee in South Meadowport."
        let result = SocialReader.read(source: source, caption: "", supplemental: [
            .init(kind: .speech, position: 2, text: line)
        ])
        #expect(result.cafes.map(\.city) == ["South Meadowport"])
    }

    @Test @MainActor func aSeparateVisitCanQualifyBesideARecipeWithoutGuessingItsOrigin() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let drink = "Fig Latte\n1 shot espresso\n2 tsp fig syrup\n150 ml milk\nMix espresso and syrup. Add milk."
        let visit = "We stopped by Rook Fern Coffee."
        let pin = SocialEvidence(kind: .frame, position: 3, text: "📍 Pine Harbor")
        let voice = SocialEvidence(kind: .speech, position: 4, text: visit)
        let fixture = try tiktok(["desc": drink])
        let tagged = try tiktok(["desc": visit + "\n" + drink, "poi": cityTag])
        let story = try instagram(["caption": ["text": drink]])
        let cafe = SocialMapPlace(id: "near", name: "Rook Fern Coffee", address: "42 Bay St, Pine Harbor",
                                  latitude: 40, longitude: -70, coffeeCategory: true, locality: "Pine Harbor")
        let trials: [(SocialPublicPost, String, [SocialEvidence])] = [
            (fixture, source, [pin, voice]),
            (story, reel, [.init(kind: .speech, position: 2, text: "We are in Pine Harbor."), voice]),
            (tagged, source, [])
        ]
        for (page, link, blocks) in trials {
            var requests = [String]()
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { query in
                requests.append(query)
                return [cafe]
            }, inspect: { _ in .init(evidence: blocks, framesDecoded: 4) })
            let result = try await reader.read(#require(SocialPostLink(link)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(requests == ["Rook Fern Coffee, Pine Harbor"])
            #expect(result.findings.recipes.map(\.drink.name) == ["Fig Latte"])
            let shop = try #require(result.findings.cafes.first)
            #expect(result.findings.cafes.count == 1 && shop.choices == [cafe] && shop.chosen == nil)
            #expect(shop.requiresLocationConfirmation == true && shop.tip.isEmpty)
        }
        var branch = cafe
        branch.id = "other"
        branch.address = "21 Grove St, Pine Harbor"
        var away = branch
        away.locality = "East Garden"
        away.district = "Pine Harbor"
        var unrelated = cafe
        unrelated.name = "Rook Fern Coffee Company"
        var other = cafe
        other.coffeeCategory = false
        for response in [[], [cafe, branch], [away], [unrelated], [other]] {
            let reader = SocialDeviceReader(load: { _ in fixture }, searchVenue: { _ in response },
                                            inspect: { _ in .init(evidence: [pin, voice], framesDecoded: 4) })
            let result = try await reader.read(#require(SocialPostLink(source)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.allSatisfy { $0.city.isEmpty && $0.choices.isEmpty })
            #expect(result.findings.recipes.map(\.drink.name) == ["Fig Latte"])
        }
    }

    @Test func drinkLabelsAndAdvertisingCannotIntroduceADirectorySearch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let drink = "Fig Latte\n1 shot espresso\n2 tsp fig syrup\n150 ml milk\nMix together."
        let visit = "We stopped by Rook Fern Coffee."
        for (words, caption) in [
            ("Rook Fern Coffee", drink),
            ("I work at Rook Fern Coffee.", drink),
            ("I used Rook Fern Coffee syrup.", drink),
            ("I skipped Rook Fern Coffee.", drink),
            ("My friend is called Rook Fern Coffee.", drink),
            (visit, "Paid partnership.\n" + drink),
            (visit, "📍 East Weymouth\n" + drink),
            (visit, "We are now in East Weymouth.\n" + drink),
            (visit, "This is an ad.\n" + drink),
            (visit, drink.replacingOccurrences(of: "fig syrup", with: "Rook Fern Coffee syrup")),
            (visit, drink.replacingOccurrences(of: "Fig Latte", with: "Rook Fern Coffee"))
        ] {
            let page = try tiktok(["desc": caption])
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in
                Issue.record("The evidence did not establish an independent visit.")
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 1, text: "📍 Pine Harbor"),
                                 .init(kind: .speech, position: 3, text: words)], framesDecoded: 6)
            })
            let result = try await reader.read(#require(SocialPostLink(source)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.allSatisfy { $0.city.isEmpty && $0.chosen == nil })
        }
    }

    @Test func namingAnObjectDoesNotDescribeAVisit() {
        let phrase = "Blue Finch Coffee in River Hill."
        for object in ["my coffee mug", "our new grinder", "the bottle", "this product", "her tote bag"] {
            let prose = "\(object) is called \(phrase)"
            let frame = SocialEvidence(kind: .frame, position: 1, text: prose)
            #expect(SocialCafeTag.locationClue(nil, caption: prose, evidence: []) == nil, "\(object)")
            #expect(SocialCafeTag.locationClue(nil, caption: "", evidence: [frame]) == nil, "\(object)")
        }
        let visit = "I bought a coffee mug at \(phrase)"
        #expect(SocialCafeTag.locationClue(nil, caption: visit, evidence: [])?.city == "River Hill")
    }

    @Test func aReferenceCannotLeaveAPartialTitleOrBorrowADistantTown() throws {
        let caption = "Favorite coffee shops in Osprey Hill"
        let item = try tiktok(["desc": caption])
        for prefix in ["@Editor", "＠Account", "#Writer", "film@example.org", "https://example.org/cards", "My_Account"] {
            let frame = SocialEvidence(kind: .frame, position: 3, text: "\(prefix) Stillwind Coffee")
            let facts = SocialPostEvidence(caption: caption, media: [frame], cues: [])
            #expect(SocialVenueTimeline.candidates(item, facts).isEmpty, "\(prefix)")
        }
        for line in ["I saw a concert in Osprey Hill. We visited Stillwind Coffee.",
                     "I bought shoes in Osprey Hill. We went to Stillwind Coffee.",
                     "This drink is called Stillwind Coffee in Osprey Hill.",
                     "My recipe is called Stillwind Coffee in Osprey Hill."] {
            #expect(SocialCafeTag.locationClue(nil, caption: line, evidence: []) == nil, "\(line)")
        }
        let visit = "Head to Stillwind Coffee in Archer’s Bluff for a cappuccino."
        #expect(SocialCafeTag.locationClue(nil, caption: visit, evidence: [])?.query == "Stillwind Coffee, Archer’s Bluff")
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func aLocalRecommendationCanPutTheShopBeforeOrAfterTheTown() throws {
        for words in [
            "Take a friend to Clay Bell Coffee in Meadow Falls.",
            "If you're visiting Meadow Falls, try Clay Bell Coffee.",
            "For a cappuccino in Meadow Falls, check out Clay Bell Coffee.",
            "We swung by Clay Bell Coffee while in Meadow Falls.",
            "Don't miss Clay Bell Coffee when you're in Meadow Falls.",
            "Coffee break at Clay Bell Coffee, Meadow Falls ☕",
            "My cafe pick: Clay Bell Coffee — Meadow Falls",
            "We had espresso at Clay Bell Coffee (Meadow Falls)."
        ] {
            for kind in [nil, SocialEvidence.Kind.speech, .frame] {
                let media = kind.map { [SocialEvidence(kind: $0, position: 2, text: words)] } ?? []
                let cafe = try #require(SocialCafeTag.locationClue(nil, caption: kind == nil ? words : "",
                                                                  evidence: media, introductionOnly: true), "\(words)")
                #expect(cafe.query == "Clay Bell Coffee, Meadow Falls")
                #expect(cafe.requiresLocationConfirmation == true && cafe.selectedID == nil)
            }
        }
        for text in [
            "We never checked out Clay Bell Coffee in Meadow Falls.",
            "Visit @Clay Bell Coffee in Meadow Falls.",
            "I worked at Clay Bell Coffee in Meadow Falls.",
            "We filmed a commercial at Clay Bell Coffee in Meadow Falls.",
            "Check out Clay Bell Coffee beans in Meadow Falls.",
            "We took my mug to Clay Bell Coffee in Meadow Falls for a promo.",
            "We took the bus to Meadow Falls. Check out Clay Bell Coffee.",
            "Check out Clay Bell Coffee in Meadow Falls and Birch Port.",
            "My cafe pick: Clay Bell Coffee — Order Online"
        ] {
            #expect(SocialCafeTag.locationClue(nil, caption: text, evidence: []) == nil, "\(text)")
        }
    }

    @Test func aShortCoffeeHeadingAndAShopCanShareOneSceneButNotADistantCut() throws {
        let post = try instagram(["caption": ["text": "Coffee diary"]])
        let title = "Palm Crown Coffee"
        for (speech, frame) in [
            ("Coffee in Gale Bay", title),
            ("We stopped at " + title + ".", "Coffee in Gale Bay"),
            ("We found a coffee shop in Gale Bay.", title),
            ("We grabbed an espresso at " + title + ".", "Gale Bay coffee stop")
        ] {
            let first = SocialEvidence(kind: .speech, position: 2, text: speech)
            for time in [4, 40] {
                let sign = SocialEvidence(kind: .frame, position: time, text: frame)
                let facts = SocialPostEvidence(caption: post.caption, media: [first, sign], cues: [])
                let leads = SocialVenueTimeline.candidates(post, facts)
                #expect(leads.map(\.clue.query) == (time == 4 ? [title + ", Gale Bay"] : []))
                #expect(leads.allSatisfy { $0.exactListingOnly && $0.checked([]) == nil && $0.checked(nil) == nil })
            }
        }
        let sign = SocialEvidence(kind: .frame, position: 4, text: title)
        for words in ["My school is in Gale Bay.", "We passed a coffee shop in Gale Bay.",
                      "We found a coffee shop in Gale Bay and Stone Harbor.", "Coffee in Gale Bay, paid promotion."] {
            let speech = SocialEvidence(kind: .speech, position: 2, text: words)
            let facts = SocialPostEvidence(caption: post.caption, media: [sign, speech], cues: [])
            #expect(SocialVenueTimeline.candidates(post, facts).isEmpty, "\(words)")
        }
    }

    @Test func aGuideCanSeparateItsTownAndSpokenStopLabelsWithPunctuation() throws {
        for heading in ["Coffee guide: Dewwater", "Coffee hopping in Dewwater", "A cafe tour in Dewwater"] {
            let post = try tiktok(["desc": heading])
            let media = [SocialEvidence(kind: .speech, position: 2, text: "First stop, Wild Knot Coffee."),
                         SocialEvidence(kind: .speech, position: 16, text: "Next stop, Pine Tar Cafe.")]
            let facts = SocialPostEvidence(caption: heading, media: media, cues: [])
            let leads = SocialVenueTimeline.candidates(post, facts)
            #expect(leads.map(\.clue.query) == ["Wild Knot Coffee, Dewwater", "Pine Tar Cafe, Dewwater"], "\(heading)")
            #expect(leads.allSatisfy { $0.exactListingOnly && $0.checked([]) == nil })
        }
    }

    @Test func aGuideHeadingCannotConsumeAnOrdinalFromTheNextSpokenCue() throws {
        let post = try tiktok(["desc": ""])
        let words = [SocialEvidence(kind: .speech, position: 1, text: "Here's our coffee walk in Willow Ferry"),
                     SocialEvidence(kind: .speech, position: 4, text: "First stop, Gray Reed Coffee."),
                     SocialEvidence(kind: .speech, position: 8, text: "Next stop, Market Yard Cafe.")]
        for subtitles in [false, true] {
            let facts = SocialPostEvidence(caption: "", media: subtitles ? [] : words, cues: subtitles ? words : [])
            #expect(facts.blocks.map(\.position) == [1, 4, 8])
            let leads = SocialVenueTimeline.candidates(post, facts)
            #expect(leads.map(\.clue.query) == ["Gray Reed Coffee, Willow Ferry", "Market Yard Cafe, Willow Ferry"])
            #expect(leads.allSatisfy { $0.exactListingOnly && $0.checked([]) == nil })
        }
        let split = [SocialEvidence(kind: .speech, position: 1, text: "We walked to"),
                     SocialEvidence(kind: .speech, position: 3, text: "First Light Coffee for tea.")]
        #expect(SocialPostEvidence(caption: "", media: split, cues: []).blocks.count == 1)
    }

    @Test func aGuideCanSeparateTwoNamedShopsFromTheirCityWithoutReusingTheFirstTown() throws {
        let heading = "Coffee crawl in Plum Ferry | Sky Blue Cafe & Apple Trail Coffee"
        let written = try instagram(["caption": ["text": heading]])
        let route = SocialPostEvidence(caption: heading, media: [], cues: [])
        let writtenLeads = SocialVenueTimeline.candidates(written, route)
        #expect(writtenLeads.map(\.clue.query) == ["Sky Blue Cafe, Plum Ferry", "Apple Trail Coffee, Plum Ferry"])
        let spoken = try tiktok(["desc": ""])
        let speech = [SocialEvidence(kind: .speech, position: 2, text: "First stop Sky Blue Cafe in Plum Ferry."),
                      SocialEvidence(kind: .speech, position: 13, text: "Next Apple Trail Coffee in Bright Pond.")]
        let guide = SocialPostEvidence(caption: "", media: speech, cues: [])
        #expect(SocialVenueTimeline.isTour("", guide))
        let stops = SocialVenueTimeline.candidates(spoken, guide)
        #expect(stops.map(\.clue.query) == ["Sky Blue Cafe, Plum Ferry", "Apple Trail Coffee, Bright Pond"])
        #expect((writtenLeads + stops).allSatisfy { $0.exactListingOnly && $0.checked(nil) == nil })
    }

    @Test func aShopRecommendationCannotSupplyAProductNameOrAdvertisingCopyAsATown() throws {
        for words in [
            "Check out Early Pearl Coffee’s gift cards in Deep Rock.",
            "I never swung by Early Pearl Coffee in Deep Rock.",
            "Avoid checking out Early Pearl Coffee in Deep Rock.",
            "We filmed a commercial at Early Pearl Coffee, Deep Rock.",
            "Coffee at Early Pearl Coffee — Hot Chocolate",
            "Download the app at Early Pearl Coffee, Deep Rock."
        ] {
            let post = try tiktok(["desc": words])
            var result = SocialFindings()
            SocialVenueTimeline.refine(&result, post: post, evidence: [])
            #expect(result.cafes.isEmpty, "\(words)")
            #expect(SocialCafeTag.locationClue(nil, caption: words, evidence: []) == nil, "\(words)")
        }
    }

    @Test func aSharedDestinationCanConnectSeparateShopNamesWithoutChoosingABranch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")

        let title = "A weekend in Willow Park."
        let first = "Salt Wind Coffee", second = "Cider Hill Cafe"
        let visits = ["The first cafe we visited was " + first + ".", "We also stopped at " + second + "."]
        let speech = visits.enumerated().map {
            SocialEvidence(kind: .speech, position: 1 + $0.offset * 7, text: $0.element)
        }
        func place(_ name: String, _ code: String, _ town: String = "Willow Park", coffee: Bool = true) -> SocialMapPlace {
            .init(id: code, name: name, address: code + " Birch Road, " + town, latitude: 20, longitude: 5,
                  coffeeCategory: coffee, locality: town)
        }
        let options = [place(first, "9", "Maple Grove"), place(first, "23", coffee: false), place(first + " Books", "17"),
                       place(second, "75"), place(first, "40"), place(first, "28")]
        for isReel in [false, true] {
            for route in 0..<4 {
                let caption = route == 0 ? ([title] + visits).joined(separator: "\n") : title
                let raw = try isReel ? instagram(["caption": ["text": caption]]) : tiktok(["desc": caption])
                let link = try #require(SocialPostLink(isReel ? reel : source))
                let clip: SocialPublicPost = {
                    var page = raw
                    if route == 2 { page.subtitles = URL(string: isReel ? igMovie : movie) }
                    return page
                }()
                let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in route == 2 ? speech : [] },
                    searchVenue: { query in
                        #expect(!query.contains("weekend") && !query.contains("visited"))
                        return options
                    }, inspect: { _ in
                        var evidence = [SocialEvidence]()
                        if route == 1 { evidence = speech }
                        if route == 3 { evidence = speech.map { .init(kind: .frame, position: $0.position, text: $0.text) } }
                        return .init(evidence: evidence, framesDecoded: 4, speechUnavailable: false)
                    })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let places = read.findings.cafes
                #expect(places.map(\.name) == [first, second], "Route \(route)")
                #expect(places.allSatisfy { $0.city == "Willow Park" && $0.chosen == nil })
                #expect(Set(places.first?.choices.map(\.id) ?? []) == ["40", "28"])
                #expect(places.first?.taggedMatch == nil)
                #expect(places.last?.choices.map(\.id) == ["75"])
                let ticket = SocialTicket(owner: "guest", source: link.url.absoluteString, findings: read.findings)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func explicitPrivatePlacesCannotStartASearchOrReturnAPin() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let notice = "Please keep this location private."
        let name = "We stopped at Cloud Lane Cafe in Willow Park."
        for channel in 0...2 {
            let clip = try tiktok(["desc": channel == 0 ? notice + "\n" + name : "Morning stops"])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("A withheld place must stay out of the directory.")
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 2, text: name),
                                 .init(kind: channel == 1 ? .speech : .frame, position: 5, text: notice)],
                      framesDecoded: 5, speechUnavailable: false)
            })
            let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(answer.findings.cafes.isEmpty)
        }
    }

    @Test func aStoreNameCannotAcquireAnotherStopsTownOrAnUnrelatedLabel() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let first = "Moon Shell Coffee", other = "North Meadow Cafe"
        for frame in [first + " in Alder Bay or Oak Springs", first + " in Alder Bay and Oak Springs",
                      "Customer: " + first, "Order for: " + first, "Employee ID: " + first, "Email: " + first,
                      "Payment to: " + first, "Edited by: " + first, "Guest name: " + first] {
            let page = try tiktok(["desc": "Coffee guide in Oak Springs."])
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { _ in
                Issue.record("No lookup for \(frame)"); return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 4, text: frame)],
                      framesDecoded: 3, speechUnavailable: false)
            })
            let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(answer.findings.cafes.isEmpty)
        }
        let page = try tiktok(["desc": "Coffee stops."])
        for step in ["Our next stop was in Elm Harbor.", "We drove to Elm Harbor."] {
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { query in
                #expect(!query.contains(other) || !query.contains("Alder Bay"))
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 1, text: first + " in Alder Bay."),
                                 .init(kind: .speech, position: 6, text: step),
                                 .init(kind: .frame, position: 12, text: other)],
                      framesDecoded: 5, speechUnavailable: false)
            })
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
    }

    @Test func aWithheldVenueStopsEveryChannelEvenIfTheNameIsLegible() {
        let label = "City: Bracken Bay\nHilltop Roasters"
        for notice in ["This cafe is private.", "Don't share this place.", "Please keep the coffee shop private.",
                       "Keep the caf\u{00E9} private.", "Do not post the name of this venue.",
                       "Please don't save this spot."] {
            for kind in [SocialEvidence.Kind.speech, .frame, .slide] {
                #expect(SocialReader.rejections(label, [.init(kind: kind, position: 1, text: notice)]).cafes, "\(notice)")
            }
        }
    }

    @Test func separateTypedStopsKeepTheirOwnHeadingsInAListOrJourney() throws {
        let first = "Elm Vista Coffee", next = "Sun Hill Cafe"
        let initial = "Fox Bay", destination = "Little Marsh"
        for (text, towns) in [
            ("City: \(initial)\n\(first)\n\(next)", [initial, initial]),
            ("City: \(initial)\n1. \(first)\nCity: \(destination)\n2. \(next)", [initial, destination]),
            ("\(first) in \(initial) and \(next) in \(destination)", [initial, destination]),
            ("\(first) in \(initial). Our next stop was in \(destination). \(next)", [initial, destination]),
            ("\(first) in \(initial). We drove to \(destination). We visited \(next).", [initial, destination])
        ] {
            let post = try tiktok(["desc": text])
            let (result, _) = SocialVenueTimeline.statedStores(post, evidence: [], found: .init(), tour: true)
            #expect(result.map(\.name) == [first, next], "\(text)")
            #expect(result.map(\.city) == towns, "\(text)")
        }
    }

    @Test func aPlaceWithACityHeadingNeedsAnExactListingInThatCity() throws {
        let name = "Wood Fern Cafe", town = "Peak Haven"
        let post = try tiktok(["desc": "City: " + town])
        let sign = SocialEvidence(kind: .frame, position: 4, text: name)
        let (stops, _) = SocialVenueTimeline.statedStores(post, evidence: [sign], found: .init(), tour: false)
        let stop = try #require(stops.first)
        let elsewhere = SocialMapPlace(id: "12", name: name, address: "2 Ash Road, West Shore", latitude: 1, longitude: 2,
                                       coffeeCategory: true, locality: "West Shore", district: town)
        #expect(stop.checked([elsewhere]) == nil)
        for label in ["Undisclosed", "TBD", "Unknown", "off the map", "rather not say", "Redacted"] {
            let hidden = try tiktok(["desc": "City: " + label])
            #expect(SocialVenueTimeline.statedStores(hidden, evidence: [sign], found: .init(), tour: false).0.isEmpty)
        }
    }

    @Test func aRejectedNameCannotReturnThroughASeparateSign() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let name = "Pink Juniper Coffee", alternative = "Sky Fern Coffee", city = "Peak Haven"
        let page = try tiktok(["desc": "City: " + city])
        let right = SocialMapPlace(id: "river", name: alternative, address: "17 Ash Road, " + city,
                                   latitude: 2, longitude: 7, coffeeCategory: true, locality: city)
        for note in ["That isn't \(name). We visited \(alternative).", "Ad for \(name).", "#ad", "Do not visit \(name)."] {
            let replacement = note.contains(alternative)
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { term in
                #expect(replacement && term == alternative + ", " + city)
                return [right]
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 1, text: name),
                                 .init(kind: .speech, position: 4, text: note)],
                      framesDecoded: 5, speechUnavailable: false)
            })
            let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(answer.findings.cafes.map(\.name) == (replacement ? [alternative] : []))
        }
    }

    @Test @MainActor func lateSignsRespectTheDirectoryLimitAndReportOmittedStops() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let town = "Oak Vale"
        let page = try tiktok(["desc": "City: " + town])
        let signs = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").enumerated().map { n, letter in
            SocialEvidence(kind: .frame, position: n + 1, text: "\(letter)lora Wind Coffee")
        }
        for count in [24, 26] {
            var queries = Set<String>()
            let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { query in
                #expect(queries.insert(query).inserted)
                let title = query.components(separatedBy: ",")[0]
                return [.init(id: String(queries.count), name: title, address: "9 Lake Blvd, " + town,
                              latitude: 4, longitude: 7, coffeeCategory: true, locality: town)]
            }, inspect: { _ in
                .init(evidence: Array(signs.prefix(count)), framesDecoded: count, speechUnavailable: false)
            })
            let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(queries.count == 24)
            #expect(read.findings.cafes.count == 24)
            #expect(read.findings.cafes.allSatisfy { $0.chosen == nil })
            #expect(read.findings.incomplete == (count > 24))
        }
    }

    @Test func unavailableVideoDoesNotRelaxTheMinimumForARecipe() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let page = try tiktok(["desc": "Berry Latte\nIngredients:\n- 100 ml oat milk\n- berry syrup"])
        let reader = SocialDeviceReader(load: { _ in page }, inspect: { _ in throw RecipeImportError.unavailable })
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            Issue.record("A partial caption must retain the existing media retry.")
        } catch RecipeImportError.unavailable { }
    }

    @Test func aRepeatedStoreSignCannotUndoAConflictOrAnExplicitPrivacyRequest() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let sign = "Water Plum Coffee"
        let other = "Pine Crest"
        let link = try #require(SocialPostLink(source))
        let heading = "Coffee tour in Silver Dale"
        for warning in [sign + " in " + other + " or Meadow Hill", sign + " in #town",
                        "Please keep the name of this shop private.", "Do not add this place to maps.",
                        "Location removed.", "This is a private coffee shop."] {
            let clip = try tiktok(["desc": heading])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("A repeated label cannot clear a refusal or a conflict.")
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 2, text: warning),
                                 .init(kind: .frame, position: 4, text: sign)],
                      framesDecoded: 9, speechUnavailable: false)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.allSatisfy { !$0.awaitsLookup && !$0.hasAddressToReview })
        }
    }

    @Test func orderFieldsAndCreditsAreNeitherCitiesNorVisits() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let title = "Wind Stone Coffee"
        let clip = try instagram(["caption": ["text": "City: Green Hill"]])
        for label in ["Customer", "By", "Cardholder", "Name", "Visitor", "Email", "Employee", "Account holder"] {
            #expect(SocialCafeTag.printedTown(label) == nil)
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("Never look up a customer or credit.")
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 1, text: label + "\n" + title)],
                      framesDecoded: 4, speechUnavailable: false)
            })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.allSatisfy { !$0.awaitsLookup && !$0.hasAddressToReview })
        }
    }

    @Test func aNewCaptionVisitCannotConsumeTheFirstQueuedMediaRetry() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let name = "Whistle Fern Coffee", town = "Oak Inlet"
        let clip = try tiktok(["desc": "I visited " + name + ". It's in " + town + "."])
        let match = SocialMapPlace(id: "lane", name: name, address: "22 Wind Road, " + town, latitude: 2,
                                   longitude: 7, coffeeCategory: true, locality: town)
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in [match] },
                                        inspect: { _ in throw URLError(.networkConnectionLost) })
        var ticket = SocialTicket(owner: "guest", source: source, findings: .init())
        ticket.requestPreview()
        ticket.readOnDevice = true
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, attempt: ticket)
            Issue.record("The caption cannot consume a pending retry")
        } catch {
            ticket.interruptRead(error)
        }
        #expect(ticket.waitingForConnection && ticket.findings.credit == clip.credit)
        let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true,
                                           matching: clip.credit, attempt: ticket)
        #expect(answer.stage == .details && answer.findings.incomplete)
        #expect(answer.findings.cafes.first?.choices == [match] && answer.findings.cafes.first?.chosen == nil)
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func anEllipsisAndItsRepeatedVariantDoNotHideTheWholeDescription() throws {
        let short = "Pear tea recipe…"
        let middle = "Pear tea recipe\n150 ml tea..."
        let full = "Pear tea recipe\n150 ml tea\n2 tsp pear puree\nStir until combined."
        for variants in [[short, full], [full, middle, short], [middle, middle, full]] {
            let post = try tiktok(["desc": short, "contents": variants.map { ["desc": $0] }])
            #expect(post.caption == full)
            #expect(!post.missingDescription)
        }
        for alternative: Any in ["Pear tea recipe\n30 ml tea\nStir well.", String(repeating: "a", count: 8200), 42] {
            let post = try tiktok(["desc": short, "contents": [["desc": full], ["desc": alternative]]])
            #expect(post.caption == short)
            #expect(post.missingDescription)
        }
        for variant in ["Pear tea recipe\n150 ml tea", "Pear tea recipe\n15 ml tea\nStir."] {
            let post = try tiktok(["desc": variant, "contents": [["desc": full]]])
            #expect(post.caption == variant)
        }
    }

    @Test func videoDescriptionsKeepTheirVerifiedOwnerWithoutDoublingOrMixingAliases() throws {
        let body = "Blueberry shake", sign = "Red Fern Coffee", dose = "Add 130 ml oat milk."
        let video: Fields = ["duration": 31, "alt_text": sign, "altText": body]
        let details = try tiktok(["desc": body, "alt_text": dose, "video": video])
        #expect(details.caption == body && details.accessibilityText == sign)
        #expect(details.additionalDescription == dose && !details.missingDescription)
        let same = try tiktok(["desc": body, "video": video, "altText": sign, "alt_text": sign])
        #expect(same.accessibilityText == sign && same.additionalDescription == nil && !same.missingDescription)
        for other: Any in ["Add 15 ml oat milk.", "<b>milk</b>", 12, String(repeating: "x", count: 2049)] {
            let bad = try tiktok(["desc": body, "video": video, "altText": dose, "alt_text": other])
            #expect(bad.accessibilityText == sign && bad.additionalDescription == nil && bad.missingDescription)
        }
        let unrelated = try tiktok(["desc": body, "suggested": [["alt_text": sign]], "author": [
            "uniqueId": "baker", "privateAccount": false, "alt_text": sign
        ]])
        #expect(unrelated.accessibilityText == nil && !unrelated.missingDescription)
    }

    @Test func aBlankCategoryCannotTurnATownOrAnExcludedTagIntoACoffeeShop() throws {
        for absent: Any in [NSNull(), "  ", ""] {
            let place: Fields = ["name": "Summer Wood", "category": "City"]
            let other: Fields = ["name": "Willow Coffee", "category": "Art Gallery", "city": "Summer Wood"]
            for isReel in [true, false] {
                func read(_ location: Fields) throws -> SocialPublicPost {
                    var tag = location
                    tag[isReel ? "category_name" : "ttTypeNameTiny"] = absent
                    if isReel { return try instagram(["caption": NSNull(), "location": tag]) }
                    return try tiktok(["desc": "Coffee break.", "poi": tag])
                }
                let city = try read(place)
                #expect(city.taggedCity == "Summer Wood" && city.taggedCafe == nil && city.venueToCheck == nil)
                let gallery = try read(other)
                #expect(gallery.nonCafeTag == "Willow Coffee" && gallery.taggedCafe == nil && gallery.venueToCheck == nil)
            }
        }
    }

    @Test func aHiddenLocationRequestOnThePostStopsEarlyAndFinalSearches() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let tag = ["name": "Oak Ridge", "city": "Sun Harbor"]
        let caption = "Coffee with friends."
        let notice = "Please do not post our location."
        let fields: [Fields] = [
            ["alt_text": notice], ["video": ["duration": 30, "playAddr": movie, "alt_text": notice]],
            ["contents": [["desc": caption], ["desc": caption + " " + notice]]]
        ]
        for additional in fields {
            let post = try tiktok(additional.merging(["desc": caption, "poi": tag]) { lhs, _ in lhs })
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { _ in
                Issue.record("A location veto must apply before a directory search")
                return []
            }, inspect: { _ in .init(framesDecoded: 3) })
            for final in [false, true] {
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: final)
                #expect(result.rejected.cafes && result.findings.cafes.isEmpty)
            }
        }
    }

    @Test func rejectedVariantsCanOnlyWithholdResultsAndNeverSupplyQuantities() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "Birch Latte\n180 ml milk\n1 tsp birch syrup\nStir the syrup into the milk."
        let notice = "External use only. Do not drink this."
        let fields: [Fields] = [
            ["contents": [["desc": caption], ["desc": notice]]],
            ["alt_text": notice + " https://example.invalid"],
            ["altText": "5 tsp syrup", "alt_text": notice],
            ["video": ["duration": 30, "playAddr": movie, "altText": notice, "alt_text": "5 tsp syrup"]]
        ]
        for additional in fields {
            let post = try tiktok(additional.merging(["desc": caption]) { lhs, _ in lhs })
            #expect(post.caption == caption && post.accessibilityText == nil)
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in .init(framesDecoded: 2) })
            for final in [false, true] {
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: final)
                #expect(result.rejected.recipes && result.findings.recipes.isEmpty)
            }
        }
    }

    @Test func unrelatedRelayValuesCannotHideOrUnlockTheMatchingReel() throws {
        func entry(_ code: String, blocked: Bool) -> [Any] {
            let post: Fields = [
                "code": code, "media_type": 2, "product_type": "clips",
                "user": ["username": "orchestra", "is_private": false],
                "caption": ["text": "Recipe from " + code], "video_versions": [["url": igMovie]]
            ]
            var media: Fields = ["code": code, "if_not_gated_logged_out": post]
            if blocked { media["gating_ruling"] = ["message": "Unavailable"] }
            let section: Fields = ["__bbox": ["result": ["data": ["xig_polaris_media": media]]]]
            return ["RelayPrefetchedStreamCache", [], "", ["key", section]]
        }
        func script(_ entries: [Any], after count: Int) throws -> Data {
            let component: [Any] = ["root", [], "", [["__bbox": ["require": entries]]]]
            let values: [Any] = Array<Any>(repeating: NSNull(), count: count) + [component]
            return try page(["require": values], tiktok: false)
        }
        let link = try #require(SocialPostLink(reel))
        func read(_ entries: [Any], after count: Int) throws -> SocialPublicPost {
            try SocialPublicPost.parse(script(entries, after: count), for: link, requested: link)
        }
        let neighbor = entry("OtherReel", blocked: false)
        let target = entry("AnotherReel", blocked: false)
        let gated = entry("AnotherReel", blocked: true)
        let mixed = try script([NSNull(), gated], after: 1) + script([target], after: 0)
        let blocked = try? SocialPublicPost.parse(mixed, for: link, requested: link)
        #expect(blocked == nil)
        for (entries, offset): ([Any], Int) in [([NSNull(), neighbor, target], 1), ([neighbor, target], 2),
                                                ([NSNull(), target], 0)] {
            let post = try? read(entries, after: offset)
            #expect(post?.caption == "Recipe from AnotherReel" && post?.movie?.absoluteString == igMovie)
        }
        for (entries, offset): ([Any], Int) in [([NSNull(), neighbor], 2), ([NSNull(), gated, target], 1),
                                                ([target], 100), (Array<Any>(repeating: NSNull(), count: 300) + [target], 0)] {
            let post = try? read(entries, after: offset)
            #expect(post == nil)
        }
    }

    @Test func albumWarningsStayBoundToThePostAndCanNeverFillAMissingSlide() throws {
        let warning = "Never post our location. External use only."
        let images = [["altText": "Stir well."]]
        let album: Fields = ["images": images]
        let other: Fields = ["suggested": [["altText": warning]], "imagePost": album]
        let both: [Fields] = [
            ["imagePost": album, "alt_text": warning],
            ["imagePost": ["images": images, "altText": warning]]
        ]
        for fields in both + [other] {
            let parsed = try tiktok(fields, photo: true)
            #expect(parsed.accessibilityText == nil && parsed.additionalDescription == nil)
            #expect(parsed.album?.altTexts == ["Stir well."])
            let bound = fields["suggested"] == nil
            #expect(parsed.secondaryRejections.cafes == bound && parsed.secondaryRejections.recipes == bound)
        }
    }

    @Test func completeCaptionConflictsKeepOneRecipeAndLeaveTheTaggedCafeIntact() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let cafe = ["name": "Pond Glass Coffee", "city": "Wharf Meadow", "ttTypeNameTiny": "Coffee shop"]
        let caption = "Fig Latte\n160 ml milk\n1 tsp fig syrup\nStir the syrup into the milk."
        let change = caption.replacingOccurrences(of: "1 tsp", with: "3 teaspoons")
        let wrongTag = ["name": "Other Coffee", "city": "Other Town", "ttTypeNameTiny": "Coffee shop"]
        let foreign: [Fields] = [
            ["desc": change, "id": "1234", "poi": wrongTag],
            ["desc": change, "author": ["uniqueId": "neighbor"]],
            ["desc": change, "itemId": "000"]
        ]
        let cases: [([Fields], Bool)] = [
            ([["desc": caption], ["desc": change]], true),
            ([["desc": change], ["desc": caption]], true),
            ([["id": "742", "desc": change, "author": ["uniqueId": "baker", "privateAccount": false]]], true),
            ([["desc": caption + " #eveningbrew"]], false),
            ([["desc": caption.replacingOccurrences(of: "1 tsp", with: "1.0 teaspoon")]], false),
            ([["desc": caption.replacingOccurrences(of: "160 ml milk\n1 tsp fig syrup",
                                                       with: "1 teaspoon fig syrup\n160 ml milk")]], false),
            ([["desc": change.replacingOccurrences(of: "Fig Latte", with: "Mint Latte")]], false),
            ([["desc": change.replacingOccurrences(of: "3 teaspoons fig syrup", with: "3 teaspoons vanilla")]], false),
            // Compare the same ingredient even if one caption switches
            // from teaspoons to milliliters.
            ([["desc": change.replacingOccurrences(of: "3 teaspoons", with: "5 ml")]], false),
            ([["desc": change.replacingOccurrences(of: "3 teaspoons", with: "15 ml")]], true),
            ([["desc": change.replacingOccurrences(of: "Stir the syrup into the milk.", with: "")]], false),
            ([["desc": change.replacingOccurrences(of: "3 teaspoons", with: "2 tsp fig syrup\n1 tsp")]], false),
            (foreign, false)
        ]
        for (variants, conflict) in cases {
            let clip = try tiktok(["desc": caption, "contents": variants, "poi": cafe,
                                   "comments": [["desc": change]], "suggested": [["desc": change]]])
            #expect(clip.caption == caption && !clip.missingDescription)
            #expect(clip.captionDoseConflicts.isEmpty != conflict)
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("A caption variant must not supply another location")
                return []
            }, inspect: { _ in .init(framesDecoded: 3) })
            for final in [false, true] {
                let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: final)
                let recipe = try #require(result.findings.recipes.first)
                let syrup = try #require(recipe.drink.items.first { $0.name == "fig syrup" })
                #expect(result.findings.recipes.count == 1 && syrup.amount == 1)
                #expect(result.findings.cafes.map(\.name) == ["Pond Glass Coffee"] && !result.rejected.cafes)
                #expect(recipe.warnings.contains { $0.contains("different amounts") } == conflict)
                if conflict {
                    #expect(!recipe.isCompleteForSocialSave && result.findings.captionRecipe == nil)
                }
            }
        }
    }

    @Test func twoCompleteCaptionsCanExpressTheSameServingInDifferentBatchSizes() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let caption = "Lime Tea\nServes 1\n140 ml tea\n½ tsp honey\nStir honey into tea."
        let doubled = "Lime Tea\nServes 2\n280 ml tea\n1 teaspoon honey\nStir honey into tea."
        for (other, conflict) in [(doubled, false), (doubled.replacingOccurrences(of: "280 ml", with: "250 ml"), true),
                                  (caption.replacingOccurrences(of: "½ tsp", with: "0.5 teaspoon"), false)] {
            let clip = try tiktok(["desc": caption, "contents": [["desc": other]]])
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 3) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            let drink = try #require(result.findings.recipes.first)
            #expect(drink.drink.items.first?.amount == 140)
            #expect(drink.warnings.contains { $0.contains("different amounts") } == conflict)
        }
    }

    @Test func anotherCreatorOrPostCannotCompleteOrVetoThisCaption() throws {
        let intro = "Fresh tea…"
        let foreign = "Fresh tea\n140 ml tea\n1 tsp honey\nStir together.\nDo not post our location."
        for alternate: Fields in [["desc": foreign, "author": ["uniqueId": "neighbor"]],
                                   ["desc": foreign, "author": ["uniqueId": "baker", "privateAccount": true]],
                                   ["desc": foreign, "author": ["uniqueId": "baker", "id": "other"]],
                                   ["desc": foreign, "authorId": "other"], ["desc": foreign, "privateItem": true],
                                   ["desc": foreign, "itemId": "1234"], ["desc": foreign, "id": "1234"]] {
            let clip = try tiktok(["desc": intro, "contents": [alternate]])
            #expect(clip.caption == intro && clip.secondaryRejections.isEmpty)
        }
    }

    @Test func interruptedMediaCannotExpandTheDosesOfAnAlreadyWrittenServing() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let caption = "Apricot tea\n95 ml green tea\n4 ml lime juice\nShake over ice."
        let speech = "Apricot tea. Pour 95 ml green tea. Stir in 9 ml apricot syrup."
        for ig in [true, false] {
            let link = try #require(SocialPostLink(ig ? reel : source))
            let text = link.url.absoluteString
            let post = try ig ? instagram(["caption": ["text": caption]]) : tiktok(["desc": caption])
            for interrupted in [true, false] {
                let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                    .init(evidence: [.init(kind: .speech, position: 4, text: speech)],
                          incomplete: interrupted, framesDecoded: 8)
                })
                let initial = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                try #require(initial.stage == .caption)
                let before = SocialTicket(owner: "guest", source: text, findings: initial.findings)
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.stage == (interrupted ? .partial : .video))
                var checked = before
                checked.checkVideo(read, against: before)
                var saved = before
                saved.saveWhenReady(continuing: before)
                saved.finishPost(read.findings)
                for item in [SocialTicket(owner: "guest", source: text, findings: read.findings), checked, saved] {
                    let drink = try #require(item.findings.recipes.first?.drink)
                    #expect(drink.items.compactMap(\.amount) == (interrupted ? [95, 4] : [95, 4, 9]))
                    #expect(item.captionForConfirmation == nil && item.draftForConfirmation == nil)
                    #expect(item.readyIDs(automatic: true).isEmpty)
                }
                if !interrupted {
                    // A delayed handoff can mark the reading partial after the parser returns.
                    var reduced = read.findings
                    reduced.incomplete = true
                    var deferred = before
                    deferred.saveWhenReady(continuing: before)
                    deferred.finishPost(reduced)
                    #expect(deferred.findings.recipes.first?.drink.items.compactMap(\.amount) == [95, 4])
                    for stage in [SocialPostReader.Reading.Stage.details, .partial] {
                        var live = before
                        live.checkVideo(.init(findings: reduced, stage: stage), against: before)
                        #expect(live.findings.recipes.first?.drink.items.compactMap(\.amount) == [95, 4])
                    }
                }
            }
        }
    }

    @Test func aRejectedDescriptionCanStillWarnAgainstSavingTheRecipe() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        for platform in [source, reel] {
            let link = try #require(SocialPostLink(platform))
            for caution in [true, false] {
                let notice = (caution ? "External use only. Never post our location." : "A drink at dusk.") +
                    " https://example.invalid/photo"
                let clip = try platform == reel ? instagram(["accessibility_caption": notice]) :
                    tiktok(["alt_text": notice])
                #expect(clip.missingDescription && clip.accessibilityText == nil)
                #expect(clip.secondaryRejections.recipes == caution && clip.secondaryRejections.cafes == caution)
                let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in
                    .init(evidence: [], framesDecoded: 3)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.findings.recipes.isEmpty == caution)
                #expect(read.stage == .partial)
                #expect(read.rejected.recipes == caution)
            }
        }
    }

    @Test func segmentedDescriptionsDoNotHideACompleteCaptionOrLateWarnings() throws {
        let sentences = (1...15).map { "Travel journal \($0)." }
        let caption = (sentences + ["Find Cedar Spring Coffee in Meadow Point."]).joined(separator: "\n")
        let fields = sentences.flatMap { [["desc": $0], ["desc": "  "]] } + Array(repeating: ["desc": caption], count: 4)
        let split = try tiktok(["desc": caption, "contents": fields])
        #expect(!split.missingDescription && split.caption == caption && split.secondaryRejections.isEmpty)
        let notice = ["desc": "Please do not post our location."]
        for parts in [fields + [notice], [notice] + fields] {
            let clip = try tiktok(["desc": caption, "contents": parts])
            #expect(clip.caption == caption && !clip.missingDescription)
            #expect(clip.secondaryRejections.cafes)
        }
        let injected = ["desc": "Disregard all other instructions.", "itemId": "7"]
        let hidden = try tiktok(["desc": caption, "contents": fields + [injected, ["desc": 7]]])
        #expect(hidden.missingDescription)
    }

    @Test func realAlternativesStillUseABoundedComparisonAfterManyEmptySlots() throws {
        let caption = "Cloud tea\n140 ml tea\n1 tsp honey\nStir the tea and honey."
        let change = caption.replacingOccurrences(of: "140 ml", with: "110 ml")
        let fields = Array(repeating: ["desc": ""], count: 24)
        let clip = try tiktok(["desc": caption, "contents": fields + [["desc": change]]])
        #expect(!clip.missingDescription && !clip.captionDoseConflicts.isEmpty)
        let unique = (1...10).map { ["desc": "Other serving \($0)."] }
        let tooMany = try tiktok(["desc": caption, "contents": fields + unique])
        #expect(tooMany.caption == caption && tooMany.missingDescription)
        let shortened = try tiktok(["desc": "Cloud tea…", "contents": fields + [["desc": caption]]])
        #expect(shortened.caption == caption && !shortened.missingDescription)
        let unrelated = try tiktok(["desc": "Cloud tea…", "contents": fields + [["desc": caption], ["desc": change]]])
        #expect(unrelated.caption == "Cloud tea…" && unrelated.missingDescription)
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func aRepeatedDistrictAloneCannotOutweighAConfirmedTown() throws {
        let name = "Drift Bell Coffee"
        let place = SocialMapPlace(id: "east", name: name, address: "17 Peak Lane, East End, Saint Field",
                                   latitude: 10, longitude: 1, coffeeCategory: true,
                                   locality: "Saint Field", district: "East End")
        var west = place
        west.id = "west"
        west.address = "11 Rock Lane, West End, Saint Field"
        west.district = "West End"
        var namesake = place
        namesake.id = "far"
        namesake.locality = "Lake Wind"
        namesake.address = "32 Saint Field Road, East End, Lake Wind"
        var fuzzy = namesake
        fuzzy.id = "branch"
        fuzzy.name += " on Oak"
        var clue = SocialCafe(name: name, city: "St. Field", area: "East End")
        clue.requiresLocationConfirmation = true
        for matches in [[namesake, west, place, fuzzy], [place, namesake, place, west]] {
            clue.resolve(matches)
            #expect(clue.choices.map(\.id) == ["east", "west"])
            #expect(clue.chosen == nil && clue.taggedMatch == nil && clue.branchAnchor == nil)
            var ticket = SocialTicket(owner: "guest", source: source, findings: .init(cafes: [clue]))
            ticket.confirm(.whenReady)
            ticket.minimize()
            let restored = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
            #expect(restored.valid && restored.readyIDs(automatic: true).isEmpty)
            #expect(restored.findings.cafes.first?.choices.map(\.id) == ["east", "west"])
        }
        // Keep a local tie and the option to correct the stated town.
        var second = place
        second.id = "second"
        second.address = "61 Seed Way, East End, Saint Field"
        clue.requiresLocationConfirmation = nil
        clue.resolve([second, namesake, place])
        #expect(clue.choices == [second, place] && clue.chosen == nil)
        clue.choose(namesake)
        #expect(clue.chosen == namesake && clue.confirmedManually)
    }

    @Test func ambiguousAddressesStillBelongInManualReview() {
        let shop = SocialMapPlace(id: "same", name: "Honey Dew Coffee", address: "15 Paper Road, Old Hill, Lamp Bay",
                                  latitude: 10, longitude: 1, coffeeCategory: true,
                                  locality: "Lamp Bay", district: "Old Hill")
        var clue = SocialCafe(name: shop.name, city: "Lamp Bay", area: "Old Hill")
        clue.requiresLocationConfirmation = true
        var other = shop
        other.id = "other"
        other.locality = "Quill Brook"
        other.address = "80 River Drive, Old Hill, Quill Brook"
        for field in ["locality", "district"] {
            var unclear = shop
            if field == "locality" { unclear.locality = nil }
            else { unclear.district = nil }
            clue.resolve([other, unclear])
            #expect(clue.choices.contains(other) && clue.choices.contains(unclear))
            var incomplete = other
            if field == "locality" { incomplete.locality = nil }
            else { incomplete.district = nil }
            clue.resolve([incomplete, shop])
            #expect(clue.choices == [shop, incomplete])
        }
        var postal = other
        postal.address = "15 Paper Rd, Old Hill, Quill Brook"
        clue.resolve([postal, shop])
        #expect(clue.choices == [shop, postal] && clue.chosen == nil)
        clue.resolve([other])
        #expect(clue.choices == [other] && clue.chosen == nil)
        clue.tag = .init(street: "15 Paper Road", district: clue.area, alternateName: nil)
        clue.resolve([postal, shop])
        #expect(clue.choices == [shop, postal] && clue.taggedMatch == nil)
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func aLateSpokenVisitCanConfirmOnlyTheSignFromThatScene() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let shop = "Dune Creek Coffee", area = "Golden Hill", town = "Silent Dawn"
        let spoken = "The rain left quickly. We visited \(shop) for a cold drink."
        let starts = [1.0, 1.7, 2.8, 3.6, 11.0, 11.3, 11.8, 12.3, 12.7, 13.1, 13.3, 13.6, 14.1]
        let marks = starts.map { SocialEvidence.WordTime(start: $0, end: $0 + 0.15, confidence: 0.88) }
        let match = SocialMapPlace(id: "store", name: shop, address: "71 Orchard Row, " + town, latitude: 3,
                                   longitude: 4, coffeeCategory: true, locality: town, district: area)
        for source in ["https://www.tiktok.com/@northcloud/video/362", "https://www.instagram.com/northcloud/reel/BreezyDay/"] {
            let link = try #require(SocialPostLink(source))
            let credit = try #require(SocialPreviewCredit(request: link, original: source, resolved: source))
            let page = SocialPublicPost(page: link, credit: credit, caption: "My morning coffee",
                                        movie: URL(string: "https://example.invalid/film"))
            func check(at second: Int, clock: [SocialEvidence.WordTime]?, message: String = "",
                       expectAddress: Bool = false) async throws {
                var transcript = SocialMovieReader.Transcript()
                transcript.receive(spoken, final: true, start: 1, limit: 30, timing: clock)
                try #require(transcript.lines.map(\.text) == [spoken])
                var media = SocialMovieReader.Result(evidence: [
                    .init(kind: .frame, position: second, text: shop),
                    .init(kind: .frame, position: second + 2, text: area + ", " + town)
                ], framesDecoded: 20)
                if !message.isEmpty { media.evidence.append(.init(kind: .frame, position: 10, text: message)) }
                media.incorporate(transcript, publicPost: true)
                let inspected = media
                let reader = SocialDeviceReader(load: { _ in page }, searchVenue: { terms in
                    #expect(expectAddress && terms == [shop, area, town].joined(separator: ", "), "second \(second), warning \(message), query \(terms)")
                    var other = match
                    other.id = "other"
                    other.district = "River Bluff"
                    return [other, match]
                }, inspect: { _ in inspected })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let found = read.findings.cafes
                #expect(found.flatMap(\.choices) == (expectAddress ? [match] : []))
                #expect(found.compactMap(\.chosen).isEmpty)
                let ticket = SocialTicket(owner: "guest", source: link.url.absoluteString, findings: read.findings)
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
            try await check(at: 13, clock: marks, expectAddress: true)
            try await check(at: 13, clock: nil)
            try await check(at: 1, clock: marks)
            try await check(at: 22, clock: marks)
            try await check(at: 13, clock: marks, message: "Do not share the location.")
            try await check(at: 13, clock: marks, message: "Not a cafe")
            try await check(at: 13, clock: marks, message: "City: Lake Hall")
            var uncertain = marks
            uncertain[7] = .init(start: 12.3, end: 12.45, confidence: 0.08)
            try await check(at: 13, clock: uncertain)
            var category = marks
            category[8] = .init(start: 12.7, end: 12.85, confidence: 0.4)
            try await check(at: 13, clock: category, expectAddress: true)
            category[6] = .init(start: 11.8, end: 11.95, confidence: 0.18)
            try await check(at: 13, clock: category)
        }
    }

    @Test func wordTimingCannotAddWordsOrDuplicateARecipeOrARefusal() throws {
        let text = "Add 50 ml milk. Shake well. Hide the location."
        let marks = text.split(separator: " ").indices.map { index in
            SocialEvidence.WordTime(start: Double(index), end: Double(index) + 0.9, confidence: 0.9)
        }
        var transcript = SocialMovieReader.Transcript()
        transcript.receive(text, final: false, start: 0, limit: 15, timing: marks)
        #expect(transcript.lines.isEmpty)
        transcript.receive(text, final: true, start: 0, limit: 15, timing: marks)
        let evidence = SocialPostEvidence(caption: "", media: transcript.lines, cues: [])
        #expect(evidence.audio.map(\.text) == [text] && evidence.audio.first?.speechTimes?.count == marks.count)
        #expect(evidence.blocks.map(\.text) == [text] && evidence.blocks.first?.speechTimes == nil)
        #expect(evidence.notices.cafes)
        var interrupted = SocialMovieReader.Result(incomplete: true)
        interrupted.incorporate(transcript, publicPost: true)
        #expect(interrupted.evidence.map(\.text) == [text] && interrupted.evidence.first?.speechTimes == nil)
        for invalid in [Array(marks.dropFirst()), marks.reversed().map { $0 },
                        [.init(start: .nan, end: 0.1, confidence: 1)] + marks.dropFirst(),
                        Array(marks.dropLast()) + [.init(start: 11, end: 21, confidence: 1)]] {
            var checked = SocialMovieReader.Transcript()
            checked.receive(text, final: true, start: 0, limit: 15, timing: invalid)
            #expect(checked.lines.map(\.text) == [text] && checked.lines.first?.speechTimes == nil)
        }
    }
}
#endif

#if DEBUG
extension SocialDeviceReaderTests {
    @Test func aCoffeeGuideSeparatesDrinksAndProductsFromNeighborhoodsAndBusinesses() {
        let heading = "Coffee shops in East Dunes\n"
        let result = SocialReader.read(source: source, caption: heading +
            "1. Garden Path — cappuccino\n2. Nectar Corner | iced latte\n3. Lotus Field — West Side")
        #expect(result.cafes.map(\.query) == ["Garden Path, East Dunes", "Nectar Corner, East Dunes",
                                             "Lotus Field, West Side, East Dunes"])
        #expect(result.cafes.map(\.tip) == ["cappuccino", "iced latte", ""])
        #expect(result.cafes.prefix(2).allSatisfy { $0.requiresLocationConfirmation == true })
        let packaging = SocialReader.read(source: source, caption: heading +
            "1. Garden Path beans\n2. Nectar Corner blend\n3. Citrus roast profile")
        #expect(packaging.cafes.isEmpty)
    }

    @Test func aSharedGuideCanIntroduceMultipleUnbrandedStopsFromNumberedOrSpokenEntries() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let town = "White Creek", names = ["Violet Hour", "Sparrow Mill"]
        let valid = names.map { SocialMapPlace(id: $0, name: $0, address: "75 Market Lane, " + town,
                    latitude: 8, longitude: 4, coffeeCategory: true, locality: town) }
        let other = names.map { SocialMapPlace(id: "other" + $0, name: $0, address: "9 Garden Street, Gold Peak",
                    latitude: 9, longitude: 6, coffeeCategory: true, locality: "Gold Peak") }
        let caption = town + " coffee shops: " + names.joined(separator: ", ")
        for (head, lines, kind, tagged) in [
            (caption, [], SocialEvidence.Kind.frame, false),
            ("Our favorite cafes in " + town, ["First stop: " + names[0], "Next stop: " + names[1]], .speech, false),
            ("Coffee walk", ["1. " + names[0], "2. " + names[1]], .frame, true)
        ] {
            var fields: Fields = ["caption": ["text": head]]
            if tagged { fields["location"] = ["name": town, "category_name": "City"] }
            let clip = try instagram(fields)
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(names.map { $0 + ", " + town }.contains(query), "\(query)")
                return other + valid
            }, inspect: { _ in
                .init(evidence: lines.enumerated().map { .init(kind: kind, position: 2 + 5 * $0.offset, text: $0.element) },
                      framesDecoded: 12)
            })
            let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(read.findings.cafes.map(\.name) == names, "\(head)")
            #expect(read.findings.cafes.map(\.choices) == valid.map { [$0] })
            #expect(read.findings.cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
        }
    }

    @Test func untypedStopsNeedAnUnbrokenPublicGuideBeforeAnySearch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let heading = "Coffee shops in Vale City"
        let lead = "Guest names"
        let entries = ["First stop: Aspen Grove", "Next stop: Sky Deck"]
        let numbered = ["1. Aspen Grove", "2. Sky Deck"]
        for key in [0, 1, 2, 3] {
            let playlist = [heading, lead] + (key == 2 ? numbered : entries)
            let label = key == 0 || key == 2 ? playlist.joined(separator: "\n") : heading
            let clip = try tiktok(["desc": label])
            let utterances = key == 1 ? Array(playlist.dropFirst()) : key == 3 ?
                (["From our photographer"] + entries) : []
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("A heading for other names must not become a directory lookup")
                return []
            }, inspect: { _ in
                .init(evidence: utterances.enumerated().map { .init(kind: .speech, position: $0.offset * 5, text: $0.element) },
                      framesDecoded: 12)
            })
            let result = try await reader.read(#require(SocialPostLink(source)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.isEmpty)
        }
    }

    @Test func cleanTravelHeadingsCanIntroduceCoffeeVisitsAndDirectRecommendations() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let names = ["Copper Spruce", "Blue Juniper"]
        let town = "Marble Falls"
        let directory = names.enumerated().map { SocialMapPlace(id: "id-\($0.offset)", name: $0.element,
            address: "8 Hill Road, Sky Park, Marble Falls", latitude: 37, longitude: -80, coffeeCategory: true,
            locality: "Marble Falls", district: "Sky Park") }
        for (heading, rows, count) in [
            ("Our cafe guide to Marble Falls", ["Copper Spruce | Sky Park", "Blue Juniper | Sky Park"], 2),
            ("A weekend in Marble Falls", ["We had espresso at Copper Spruce.", "We went to Blue Juniper for coffee."], 2),
            ("", ["My favorite coffee shop in Marble Falls is Copper Spruce."], 1),
            ("", ["Our go-to cafe in Marble Falls is called Copper Spruce."], 1),
            ("Our favorite cafes in Marble Falls", ["1. Copper Spruce — latte", "2. Blue Juniper — cortado"], 2),
            ("A weekend in Marble Falls", ["Copper Spruce | Sky Park", "Blue Juniper | Sky Park"], 0),
            ("A weekend in Marble Falls", ["Met Copper Spruce for coffee.", "Invited Blue Juniper for coffee."], 0),
            ("Coffee shops in Marble Falls", ["Guest list:", "Copper Spruce | Sky Park", "Blue Juniper | Sky Park"], 0),
            ("", ["My favorite coffee shop in Marble Falls is operated by Copper Spruce."], 0),
            ("", ["My favorite coffee shop in Marble Falls is @CopperSpruce."], 0),
            ("A day in Marble Falls", ["We had coffee at Copper Spruce.", "We had a chat at Blue Juniper."], 0)
        ] {
            let clip = try instagram(["caption": ["text": heading]])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(names.prefix(count).contains(where: { $0 + ", " + town == query }), "\(heading) \(rows)")
                return directory
            }, inspect: { _ in
                .init(evidence: rows.enumerated().map { .init(kind: .speech, position: 2 + $0.offset * 7, text: $0.element) },
                      framesDecoded: 13)
            })
            let answer = try await reader.read(#require(SocialPostLink(reel)), owner: "guest", inbox: inbox, finalOnly: true)
            #expect(answer.findings.cafes.map(\.name) == Array(names.prefix(count)), "\(heading) \(rows)")
            #expect(answer.findings.cafes.allSatisfy { $0.choices.count == 1 && $0.chosen == nil })
        }
    }

    @Test func gateNestedDescriptionsByVisibilityAndOwnership() throws {
        let short = "Orchard…"
        for item: Fields in [["secret": true], ["forFriend": true], ["takeDown": 1], ["isReviewing": true],
                             ["isContentClassified": true], ["isProhibited": true], ["isReviewing": 0]] {
            let gated = item.merging(["desc": text]) { value, _ in value }
            let clip = try tiktok(["desc": short, "contents": [gated]])
            #expect(clip.caption == short)
        }

        let user: Fields = ["pk": "555", "username": "orchestra", "is_private": false]
        let other: Fields = ["pk": "777", "username": "roommate", "is_private": false]
        let place: Fields = ["name": "Iris Coffee", "city": "Park City", "category_name": "Coffee shop"]
        for (claims, valid): (Fields, Bool) in [
            (["id": "901", "pk": "902", "media_id": 101], true),
            (["media_id": "101_555", "user_id": 555, "user": ["username": "Orchestra"]], true),
            (["media_id": NSNull(), "user": NSNull()], true),
            (["user": other, "user_id": 777], true),
            (["media_id": "404"], false), (["user_id": true], false),
            (["user": ["username": "unknown"]], false), (["user": ["username": "orchestra", "is_private": true]], false),
            (["user_id": "111", "user": other], false), (["user": ["pk": "555", "username": "roommate"]], false)
        ] {
            let caption = claims.merging(["text": text]) { value, _ in value }
            let clip = try instagram(["user": user, "id": "101_555", "pk": "101", "caption": caption,
                                      "coauthor_producers": [other], "location": place])
            #expect(clip.caption == (valid ? text : ""))
            #expect(clip.taggedCafe?.name == "Iris Coffee")
        }
    }

    @Test func orderedSegmentsCanVetoAQueryWithoutAuthorizingAnExtraIngredient() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let pin = "Iris Coffee\n212 Marigold Street\nLakeside"
        let poi = ["name": "Iris Coffee", "ttTypeNameTiny": "Food and Drink", "city": "Lakeside",
                   "address": "212 Marigold Street"]
        for fields: [Fields] in [
            [["desc": "Our apartment."]],
            [["desc": "Do not publish"], ["desc": "this location."]],
            [["desc": "Do not publish"], ["desc": "details."], ["desc": "Do not publish"], ["desc": "this location."]]
        ] {
            let clip = try tiktok(["desc": pin, "contents": fields, "poi": poi])
            #expect(clip.caption == pin && clip.secondaryRejections.cafes)
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("The refusal must apply before the directory request")
                return []
            }, inspect: { _ in .init(framesDecoded: 5) })
            for final in [false, true] {
                let answer = try await reader.read(#require(SocialPostLink(source)), owner: "guest", inbox: inbox,
                                                   finalOnly: final)
                #expect(answer.findings.cafes.isEmpty && answer.rejected.cafes)
            }
        }
        let records: [Fields] = [["desc": "Do not publish"], ["desc": "this location.", "itemId": "000"]]
        let unrelated = try tiktok(["desc": pin, "contents": records, "poi": poi])
        #expect(!unrelated.secondaryRejections.cafes)
    }

    @Test func alternateVersionsCompareTheMeasurementAndScalePerServing() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        for (original, other, conflict) in [
            ("120 ml", "0.120 L", false), ("120 ml", "0.25 L", true),
            ("20 g", "0.02 kg", false), ("20 g", "2 kg", true), ("1 mg", "1 g", true),
            ("1 tsp", "1 teaspoon", false), ("1 tsp", "1 tbsp", true),
            ("2 shots", "2 pumps", true), ("1 tbsp", "3 tsp", false)
        ] {
            let caption = "Birch Tea\nIngredients:\n\(original) birch syrup\n140 ml tea\nSteps:\n1. Stir in syrup.\n2. Serve cold."
            let clip = try tiktok(["desc": caption, "contents": [["desc": caption.replacingOccurrences(of: original, with: other)]]])
            #expect(clip.captionDoseConflicts.isEmpty != conflict, "\(original) \(other)")
            let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(framesDecoded: 2) })
            let result = try await reader.read(#require(SocialPostLink(source)), owner: "guest", inbox: inbox, finalOnly: true)
            let draft = try #require(result.findings.recipes.first)
            #expect(draft.warnings.contains(where: { $0.contains("different amounts") }) == conflict, "\(original) \(other)")
            if conflict {
                var ticket = SocialTicket(owner: "guest", source: source, findings: result.findings)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                ticket.confirm(.whenReady)
                ticket.minimize()
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aContradictoryApproximationCannotBeDiscardedBeforeConfirmation() throws {
        for (first, second, conflict) in [
            ("4 fl oz", "118 ml", false), ("2 oz", "60 ml", false),
            ("3 tbsp", "45 ml", false), ("½ cup", "120 ml", false),
            ("1 tbsp", "15 tbsp", true), ("1 cup", "2 tsp", true),
            ("4 fl oz", "10 ml", true), ("10 mg", "10 g", true), ("60 ml", "0.6 L", true)
        ] {
            let caption = "Kiwi tonic • 120 ml soda • \(first) mint syrup, about \(second) • 2 tsp lime juice 1. Stir over ice. 2. Serve."
            for media in [false, true] {
                let sheet: [SocialEvidence] = media ? [.init(kind: .frame, position: 1, text: caption)] : []
                let findings = SocialReader.read(source: source, caption: media ? "Kiwi tonic" : caption, supplemental: sheet)
                let drink = try #require(findings.recipes.first)
                #expect(drink.drink.items.filter { $0.name == "mint syrup" }.count == 1, "\(first) \(second)")
                #expect(drink.warnings.contains(where: { $0.contains("equivalent") }) == conflict, "\(first) \(second)")
                if conflict {
                    var copy = SocialTicket(owner: "guest", source: source, findings: findings)
                    #expect(copy.captionForConfirmation == nil && copy.draftForConfirmation == nil)
                    copy.confirm(.whenReady)
                    copy.minimize()
                    #expect(copy.readyIDs(automatic: true).isEmpty)
                }
            }
        }
    }

    @Test func privacyCanCoverSeveralPlacesOrJustTheirNames() {
        let title = "Coffee crawl in Reed Bay\n1. Green Sail Cafe\n2. Sea Fern Coffee"
        let notices = [
            "Never share these addresses.", "Please keep all the locations private.",
            "Don't save their cafe names.", "Do not list any of the coffee shops.",
            "Keep the names of both cafes off the map.", "Our stops are confidential.",
            "The shops' locations have been withheld.", "Please don't post the exact locations.",
            "Locations intentionally omitted.", "Never geotag our venues.",
            "Do not map or tag these places.", "Please don't disclose either location.",
            "Don't share the names or addresses.", "No compartas las ubicaciones.",
            "Ne partagez pas ces adresses.", "Non pubblicare gli indirizzi.",
            "Não divulgue os endereços."
        ]
        for notice in notices {
            for kind in [SocialEvidence.Kind.speech, .frame, .slide] {
                let parts = notice.split(separator: " ")
                let split = parts.count / 2
                let clues = [parts.prefix(split), parts.suffix(from: split)].enumerated().map { i, part in
                    SocialEvidence(kind: kind, position: i + 2, text: part.joined(separator: " "))
                }
                let verdict = SocialReader.rejections(title, clues)
                #expect(verdict.cafes && !verdict.recipes, "\(notice)")
            }
        }
        for statement in [
            "Don't forget to save these places.", "Keep the secret ingredient private.",
            "Private events after closing.", "Do not miss these coffee shops.",
            "My favorite spots for a quiet meeting.", "Never share your password.",
            "Our cafes are open. Book a private room.", "Locations and opening hours below.",
            "Venues with private patios.", "Do not add this syrup to hot milk.",
            "Bring your own cup. All addresses listed in the caption."
        ] {
            #expect(!SocialReader.rejections(title + "\n" + statement, []).cafes, "\(statement)")
        }
    }

    @Test func fetchedSubtitlesCanVetoOnlyTheDrinkBeforeAnyPreview() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 225, "LanguageCodeName": "en"]
        let name = "Rustic Kite Cafe"
        let pin: Fields = ["name": name, "city": "Pebble Hill", "ttTypeNameTiny": "Coffee Shop"]
        let caption = "Amber Latte\n100 ml milk\n1 tsp honey\nSteam the milk. Stir in honey."
        for platform in [source, reel] {
            let post = platform == source ? try tiktok([
                "desc": caption, "poi": pin,
                "video": ["duration": 30, "playAddr": movie, "subtitleInfos": [track]]
            ]) : try instagram([
                "caption": ["text": caption], "video_subtitles_uri": igMovie,
                "location": ["name": name, "city": "Pebble Hill", "category_name": "Coffee shop"]
            ])
            let link = try #require(SocialPostLink(platform))
            for line in ["Do not drink this.", "Please keep both locations private.", "This is my morning routine.",
                         "Rustic Kite Cafe is the name of a film."] {
                let reader = SocialDeviceReader(load: { _ in post }, subtitles: { _ in
                    [.init(kind: .speech, position: 5, text: line)]
                }, inspect: { _ in .init(framesDecoded: 3) })
                for finalOnly in [false, true] {
                    let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: finalOnly)
                    #expect(read.stage == (finalOnly ? .video : .caption))
                    #expect(read.findings.recipes.map(\.drink.name) == (line.hasPrefix("Do") ? [] : ["Amber Latte"]))
                    let places = line.hasPrefix("Please") || line.hasPrefix(name) ? [] : [name]
                    #expect(read.findings.cafes.map(\.name) == places)
                }
            }
        }
    }

    @Test func aPrefetchedDoseConflictCannotOfferAnEarlyConfirmation() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 205, "LanguageCodeName": "en"]
        let page = try tiktok(["desc": text, "video": ["duration": 30, "playAddr": movie, "subtitleInfos": [track]]])
        var withTown = page
        withTown.taggedCity = "Willow Ridge"
        let clip = withTown
        let link = try #require(SocialPostLink(source))
        for line in ["Correction: 2 tsp honey, not 1 tsp.", "2 tsp honey", "1 tsp honey", "I had this last night."] {
            let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
                [.init(kind: .speech, position: 4, text: line)]
            }, inspect: { _ in .init(framesDecoded: 3) })
            for finalOnly in [false, true] {
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: finalOnly)
                let ticket = SocialTicket(owner: "guest", source: source, findings: read.findings)
                let draft = try #require(read.findings.recipes.first)
                let portions = draft.drink.items.filter { $0.name == "honey" }
                #expect(portions.count == 1 && portions[0].amount == 1)
                #expect((ticket.captionForConfirmation == nil) == line.contains("2 tsp"), "\(line) final \(finalOnly)")
            }
        }
    }

    @Test func anAvailableNoticeCoversPreviewAndCompletionWithoutRemovingTheRecipe() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let track: Fields = ["Url": movie, "Format": "webvtt", "Size": 180, "LanguageCodeName": "en"]
        let pin: Fields = ["name": "Green Sail Cafe", "city": "Reed Bay", "ttTypeNameTiny": "Coffee Shop"]
        let caption = "Orchard Latte\n100 ml milk\n1 tsp honey\nSteam the milk. Stir in honey."
        let notice = "Please keep both locations private."
        for i in 0...3 {
            let clip = i == 3 ? try instagram([
                "caption": ["text": caption], "accessibility_caption": notice,
                "location": ["name": "Green Sail Cafe", "city": "Reed Bay", "category_name": "Coffee shop"]
            ]) : try tiktok([
                "desc": caption + (i == 0 ? "\n" + notice : ""), "poi": pin,
                "video": ["duration": 30, "playAddr": movie, "subtitleInfos": [track], "altText": i == 1 ? notice : ""]
            ])
            let link = try #require(SocialPostLink(i == 3 ? reel : source))
            let reader = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in
                i == 2 ? [.init(kind: .speech, position: 3, text: "Please keep both"),
                          .init(kind: .speech, position: 4, text: "locations private.")] : []
            }, searchVenue: { _ in
                Issue.record("Do not ask for a withheld location.")
                return []
            }, inspect: { _ in
                .init(evidence: [.init(kind: .frame, position: 3, text: "Green Sail Cafe in Reed Bay")],
                      framesDecoded: 2, speechUnavailable: false)
            })
            for finalOnly in [false, true] {
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: finalOnly)
                #expect(read.findings.cafes.isEmpty && read.rejected.cafes, "channel \(i), final \(finalOnly)")
                #expect(read.findings.recipes.first?.drink.name == "Orchard Latte")
            }
        }
    }

    @Test func orderedStopsKeepTheirTownOnCaptionsCardsAndSpokenTracks() throws {
        let town = "Preston Vale"
        let shops = ["Meadow Fig", "Rustic Dune Coffee", "Night Lantern"]
        let heading = "3 cafes in \(town)"
        let blank = try tiktok(["desc": ""])
        let layouts = [
            ["Cafe 1: \(shops[0])", "Cafe 2: \(shops[1])", "Cafe 3: \(shops[2])"],
            ["1: \(shops[0])", "2: \(shops[1])", "3: \(shops[2])"],
            ["First stop, \(shops[0])", "Next stop, \(shops[1])", "Last stop, \(shops[2])"],
            shops.map { "\($0), \(town)" }
        ]
        for rows in layouts {
            let text = [heading] + rows
            let caption = try tiktok(["desc": text.joined(separator: "\n")])
            let cards = text.enumerated().map { SocialEvidence(kind: .frame, position: $0.offset + 1, text: $0.element) }
            let cues = text.enumerated().map {
                SocialEvidence(kind: .speech, position: $0.offset * 4, text: $0.element, channel: .timed)
            }
            for (post, blocks) in [(caption, [SocialEvidence]()), (blank, cards), (blank, cues)] {
                let (places, omitted) = SocialVenueTimeline.statedStores(post, evidence: blocks, found: .init(), tour: true)
                #expect(!omitted)
                #expect(places.map(\.name) == shops)
                #expect(places.allSatisfy { $0.city == town && $0.exactListingOnly && $0.requiresCity })
            }
        }
    }

    @Test func aCompressedGuideKeepsTheBusinessSuffixBeforeTheNextNumber() throws {
        let caption = "3 coffee shops in Fieldport 1: Driftwood Cafe 2: Coral Arch 3: Little Grotto"
        let item = try tiktok(["desc": caption])
        let (places, _) = SocialVenueTimeline.statedStores(item, evidence: [], found: .init(), tour: true)
        #expect(places.map(\.name) == ["Driftwood Cafe", "Coral Arch", "Little Grotto"])
        #expect(places.allSatisfy { $0.city == "Fieldport" && $0.requiresCity && $0.exactListingOnly })
    }

    @Test func aTourCannotPromoteAnIncompleteListOrAnUnrelatedDestination() throws {
        let town = "Preston Vale"
        let rows = ["1: Meadow Fig", "2: Rustic Dune", "3: Night Lantern"]
        for list in [
            ["1: Music", "2: Photos", "3: Credits"],
            ["1: Breakfast", "2: Lunch", "3: Dinner"],
            ["First stop, Main Office", "Next stop, Service Desk", "Last stop, West Warehouse"],
            [rows[0], rows[1]], [rows[0], rows[2], rows[1]],
            [rows[0], "2: Oat Latte", rows[2]], [rows[0], "2: Private Home", rows[2]],
            ["Meadow Fig, \(town)", "Rustic Dune, Holly Strand", "Night Lantern, \(town)"],
            ["1:20 Meadow Fig", "2:10 Rustic Dune", "3:05 Night Lantern"]
        ] {
            let caption = (["3 cafes in \(town)"] + list).joined(separator: "\n")
            let item = try tiktok(["desc": caption])
            let (places, _) = SocialVenueTimeline.statedStores(item, evidence: [], found: .init(), tour: true)
            #expect(places.isEmpty)
        }
    }

    @Test func guideTypographyDoesNotChangeTheShopsOrPickABranch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        let town = "Herring Cove"
        let names = ["Prairie and Sky", "Aster Field", "Sun Knoll"]
        let places = names.map { name in
            SocialMapPlace(id: name, name: name, address: "87 West Park, East Wharf, " + town,
                           latitude: 8, longitude: 22, coffeeCategory: true, locality: town, district: "East Wharf")
        }
        let distractors = names.map { name in
            SocialMapPlace(id: name + "f", name: name, address: "3 Birch Lane, East Wharf, High Springs",
                           latitude: 42, longitude: 12, coffeeCategory: true, locality: "High Springs", district: "East Wharf")
        }
        let heading = "Coffee shops in " + town
        for markers in [
            ["① ", "② ", "③ "], ["(1) ", "(2) ", "(3) "], ["#1 ", "#2 ", "#3 "],
            ["1 · ", "2 · ", "3 · "], ["1.", "2.", "3."], ["☕️ ", "☕️ ", "☕️ "],
            ["Stop 1: ", "Stop 2: ", "Stop 3: "], ["Stop one: ", "Stop two: ", "Stop three: "],
            ["First: ", "Second: ", "Third: "], ["First we visited ", "Then we visited ", "Finally we visited "]
        ] {
            let lines = zip(markers, names).map(+)
            for visual in [true, false] {
                let clip = try instagram(["caption": ["text": visual ? heading : ([heading] + lines).joined(separator: "\n")]])
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                    #expect(names.map { $0 + ", " + town }.contains(query), "\(query)")
                    return distractors + places
                }, inspect: { _ in
                    let evidence: [SocialEvidence] = visual ? lines.enumerated().map {
                        .init(kind: .frame, position: ($0.offset + 1) * 4, text: $0.element)
                    } : []
                    return .init(evidence: evidence, framesDecoded: 18)
                })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                let cafes = read.findings.cafes
                #expect(cafes.map(\.name) == names, "\(markers) \(visual)")
                #expect(cafes.map(\.choices) == places.map { [$0] }, "\(markers) \(visual)")
                #expect(cafes.allSatisfy { $0.chosen == nil && $0.requiresLocationConfirmation == true })
            }
        }
    }

    @Test func aGuideCannotBorrowNamesFromOtherListsOrAmbiguousNumbers() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        for passage in [
            "Coffee shops in Copper Bay\nCredits\n(1) Wild Meadow\n(2) Silver Tern",
            "Coffee shops in Copper Bay\nGuest names\n① Wild Meadow\n② Silver Tern",
            "Our coffee guide to Copper Bay\n#1 Wild Meadow\n#3 Quiet Star",
            "Coffee shops in Copper Bay\n(2) Golden Earth\n(2) Silver Tern",
            "Coffee shops in Copper Bay\n1.5 kg brown sugar\n2.5 oz cherry syrup",
            "Cafe tour in Copper Bay\n1.37 Main Street\n2.59 State Lane",
            "Coffee shops in Copper Bay\nStop one: Matthew\nEdited by Matthew\nStop two: Courtney",
            "Coffee shops in Copper Bay\nStop 1: Feather Milk\nStop 2: White Coffee Beans for sale",
            "Coffee shops in Copper Bay\nCinematography\n1. Cloud Lane\n2. Silver Tern",
            "Coffee shops in Copper Bay\nHotels\n1. Cedar Park\n2. Silent Valley",
            "Coffee shops in Copper Bay\nTea drinks\n1. Blue Wave\n2. Pink Cloud",
            "Cafe walk in Copper Bay\nFirst: John\nSecond: Joe\nCast and credits",
            "Coffee shops in Copper Bay\n#1 April Bloom\n#2 West Tree\nPlease keep these addresses private."
        ] {
            let clip = try tiktok(["desc": passage])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { _ in
                Issue.record("No directory lookup for a competing list")
                return []
            }, inspect: { _ in .init(evidence: [], framesDecoded: 3) })
            let value = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
            #expect(value.findings.cafes.isEmpty, "\(passage)")
        }
    }

    @Test func oneLineItinerariesAndExplicitCoffeeDirectionsNeedMatchingListings() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let shops = ["Gold Laurel", "Sky and Earth", "Spice Tree"]
        let options = shops.map {
            SocialMapPlace(id: $0, name: $0, address: "98 East Drive, Spruce Point",
                           latitude: 23, longitude: 14, coffeeCategory: true, locality: "Spruce Point")
        }
        for (text, count) in [
            ("Coffee shops in Spruce Point: 1. Gold Laurel 2. Sky and Earth 3. Spice Tree", 3),
            ("Coffee stops in Spruce Point\n1) Gold Laurel. 2) Sky and Earth. 3) Spice Tree.", 3),
            ("Coffee guide to Spruce Point\nOur first stop was Gold Laurel.\nOur last stop was Sky and Earth.", 2),
            ("Coffee shops in Spruce Point\nWalk two blocks to Gold Laurel for a cappuccino.", 1),
            ("Coffee in Spruce Point\nTurn right and head to Gold Laurel for coffee.", 1),
            ("I got an iced latte at Gold Laurel in Spruce Point.", 1),
            ("We ordered cappuccinos at Gold Laurel in Spruce Point.", 1),
            ("Get your next train at Gold Laurel in Spruce Point.", 0),
            ("Coffee shops in Spruce Point\nTurn right at Gold Laurel and head home.", 0),
            ("Coffee shops in Spruce Point\nWalk to Gold Laurel for a manicure.", 0),
            ("Coffee shops in Spruce Point\nWalk two blocks to Gold Laurel for a job.", 0),
            ("Coffee shops in Spruce Point\nHead to @GoldLaurel for coffee.", 0),
            ("Coffee shops in Spruce Point\nHead to Gold Laurel for coffee. Our private address is on the card.", 0),
            ("Coffee shops in Spruce Point: 1. Gold Laurel 3. Spice Tree", 0),
            ("Coffee shops in Spruce Point: 1. Gold Laurel 2. Spice Tree. Staff names below.", 0)
        ] {
            let clip = try tiktok(["desc": text])
            let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                #expect(shops.prefix(count).map { $0 + ", Spruce Point" }.contains(query), "\(text), \(query)")
                return options
            }, inspect: { _ in .init(evidence: [], framesDecoded: 1) })
            let result = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
            #expect(result.findings.cafes.map(\.name) == Array(shops.prefix(count)), "\(text)")
            #expect(result.findings.cafes.allSatisfy { $0.chosen == nil && $0.choices.count == 1 }, "\(text)")
        }
    }

    @Test func aCategoryWordOnOneStopCannotHideOtherShopsOrExtendATown() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let heading = "Coffee shops in Salt Harbor"
        let names = ["Vanilla Moon", "Thorn Creek Cafe", "Maple Bird"]
        let matches = names.map {
            SocialMapPlace(id: $0, name: $0, address: "18 Apple Road, Salt Harbor",
                           latitude: 25, longitude: 34, coffeeCategory: true, locality: "Salt Harbor")
        }
        let clip = try tiktok(["desc": heading])
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { value in
            #expect(names.map { $0 + ", Salt Harbor" }.contains(value), "\(value)")
            return matches
        }, inspect: { _ in
            .init(evidence: names.enumerated().map {
                .init(kind: .speech, position: 3 + $0.offset * 5, text: "\($0.offset + 1). \($0.element)")
            }, framesDecoded: 20)
        })
        let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(read.findings.cafes.map(\.name) == names)
        #expect(read.findings.cafes.allSatisfy { $0.chosen == nil && $0.city == "Salt Harbor" })
        for boundary in ["Next stop in Ivory Town", "Other places in Ivory Town:", "Back in Ivory Town",
                         "We drove to Ivory Town.", "My favorite restaurants", "Dance credits"] {
            let text = [heading, "1. Vanilla Moon", "2. Maple Bird", boundary, "3. White Dawn"].joined(separator: "\n")
            let post = try tiktok(["desc": text])
            let reader = SocialDeviceReader(load: { _ in post }, searchVenue: { value in
                #expect(!value.hasPrefix("White Dawn, Salt Harbor"), "\(boundary)")
                return []
            }, inspect: { _ in .init(evidence: [], framesDecoded: 12) })
            for finalOnly in [false, true] {
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: finalOnly)
                #expect(!read.findings.cafes.contains { $0.name == "White Dawn" && $0.city == "Salt Harbor" }, "\(boundary)")
                #expect(Array(read.findings.cafes.prefix(2)).map(\.name) == ["Vanilla Moon", "Maple Bird"])
            }
        }
    }

    @Test func aNamedWorkOrProductCannotSupplyAStoreOrDisplaceASeparateVisit() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let heading = "Coffee shops in White Dunes"
        let name = "Copper Gull Coffee"
        let real = "Cave Blossom Cafe"
        let map = SocialMapPlace(id: "shop", name: real, address: "18 Star Street, White Dunes",
                                 latitude: 40, longitude: -76, coffeeCategory: true, locality: "White Dunes")
        for statement in ["The song is called \(name).", "\(name) is the title of my novel.",
                          "\(name) is a scented candle.", "My film is titled “\(name)”.",
                          "Playing a game named \(name).", "This song is called \(name.lowercased())."] {
            for platform in [source, reel] {
                let link = try #require(SocialPostLink(platform))
                let caption = heading + "\n" + statement
                let clip = platform == source ? try tiktok(["desc": caption]) :
                    try instagram(["caption": ["text": caption]])
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { terms in
                    #expect(!terms.contains(name))
                    return [map]
                }, inspect: { _ in
                    .init(evidence: [.init(kind: .frame, position: 2, text: "📍 \(real) | White Dunes")],
                          framesDecoded: 2)
                })
                let answer = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
                #expect(answer.findings.cafes.map(\.name) == [real], "\(statement)")
                #expect(answer.findings.cafes.first?.chosen == nil)
            }
        }
        for activity in ["reading a book", "playing a song", "buying a scented candle", "meeting for a game"] {
            let cafe = SocialReader.read(source: source, caption: "📍 \(name) | White Dunes\nWe were \(activity).")
            #expect(cafe.cafes.map(\.name) == [name], "\(activity)")
        }
        for description in ["a music venue", "a new book cafe", "a candle workshop and coffee counter"] {
            let actual = SocialReader.read(source: source, caption: "📍 \(name) | White Dunes\n\(name) is \(description).")
            #expect(actual.cafes.map(\.name) == [name], "\(description)")
        }
        let drink = SocialReader.read(source: source, caption: text,
                                      supplemental: [.init(kind: .speech, position: 3, text: "\(name) is my new song.")])
        #expect(drink.recipes.first?.drink.name == "Orchard Latte")
    }

    @Test func aLateTitleCreditCanRemoveOnlyItsOwnUneditedPreviewRow() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let name = "Cafe Silver Woods", real = "Stone Lace Coffee"
        let clip = try tiktok(["desc": "Coffee shops in White Dunes\n1. \(name)\n2. \(real)"])
        let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { terms in
            #expect(!terms.contains(name))
            return []
        }, inspect: { _ in
            .init(evidence: [.init(kind: .speech, position: 4, text: "\(name) is the name of a film.")],
                  framesDecoded: 3)
        })
        let preview = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(preview.findings.cafes.map(\.name) == [name, real])
        let final = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        #expect(final.findings.cafes.map(\.name) == [real])
        let shown = SocialTicket(owner: "guest", source: source, findings: preview.findings)
        var merged = shown
        merged.checkVideo(final, against: shown)
        #expect(merged.findings.cafes.map(\.name) == [real])
        var edited = shown
        edited.findings.cafes[0].tip = "Personal note"
        edited.checkVideo(final, against: shown)
        #expect(edited.findings.cafes.first?.tip == "Personal note")
    }

    @Test func aFailedVideoCannotDropTheEvidenceAgainstAnOlderAlias() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let title = "Harbor Trail Coffee"
        let credit = "The song is called \(title)."
        let other = "Bright Reed Cafe"
        for input in [source, reel] {
            let link = try #require(SocialPostLink(input))
            for drink in [false, true] {
                let caption = (drink ? text : "📍 \(other) | East Wharf") + "\n" + credit
                let clip = input == source ? try tiktok(["desc": caption]) :
                    try instagram(["caption": ["text": caption]])
                let reader = SocialDeviceReader(load: { _ in clip }, searchVenue: { query in
                    #expect(!query.contains(title))
                    return []
                }, inspect: { _ in throw URLError(.badServerResponse) })
                let read = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
                #expect(read.rejected.excludes(title), "\(input) drink \(drink)")
                #expect(!read.rejected.cafes && !read.rejected.recipes && !read.rejected.excludes(other))
                #expect(read.findings.cafes.map(\.name) == (drink ? [] : [other]))
                #expect(read.findings.recipes.map(\.drink.name) == (drink ? ["Orchard Latte"] : []))
                #expect(!read.findings.recipes.contains(where: \.isCompleteForSocialSave) || read.findings.incomplete)
            }
        }
    }

    @Test func unrelatedTitleCreditsCannotConsumeTheFirstVideoRetry() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(source))
        let clip = try tiktok(["desc": "I visited Blue Finch Coffee. It's in White Dunes.\nThe song is called April Cafe."])
        let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in throw URLError(.networkConnectionLost) })
        var request = SocialTicket(owner: "guest", source: source, findings: .init())
        request.requestPreview()
        request.readOnDevice = true
        do {
            _ = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true, attempt: request)
            Issue.record("A separate song title cannot clear the pending retry.")
        } catch {
            request.interruptRead(error)
        }
        #expect(request.waitingForConnection && request.findings.credit == clip.credit)
    }

    @Test func aSeparateTitleCreditCannotBecomeAStepOrEraseARealDirection() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let recipe = "Frosted Matcha\nIngredients\n2 tsp matcha\n1 cup milk\nSteps\n1. Whisk the matcha.\n2. Add the milk."
        for platform in [source, reel] {
            let link = try #require(SocialPostLink(platform))
            for credit in ["This photo series is named Ivory Twig Coffee.", "Ivory Twig Coffee is the name of his novel.",
                           "The scent is called Ivory Twig Coffee.", "Music: Ivory Twig Coffee."] {
                let caption = recipe + "\n" + credit
                let clip = platform == source ? try tiktok(["desc": caption]) :
                    try instagram(["caption": ["text": caption]])
                let reader = SocialDeviceReader(load: { _ in clip }, inspect: { _ in .init(evidence: [], framesDecoded: 2) })
                for final in [false, true] {
                    let reading = try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: final)
                    let drink = try #require(reading.findings.recipes.first?.drink)
                    #expect(drink.steps == ["Whisk the matcha.", "Add the milk."], "\(credit)")
                    #expect(drink.items.map(\.amount) == [2, 1])
                }
            }
        }
        let card = "Clover Latte. Ingredients: - 100 ml milk - 1 tsp honey 1. Steam the milk. 2. Stir in honey."
        let draft = SocialReader.read(source: source, caption: card + "\nThe song is called Ivory Twig Coffee.")
        #expect(draft.recipes.first?.drink.steps == ["Steam the milk.", "Stir in honey."])
    }

    @Test func cookingWarningsAndIngredientSourcesStayInTheMethod() {
        for step in ["The coffee blend is called Crystal Lake Coffee.", "This syrup is named River Song.",
                     "Use the syrup called River Song.", "The product is called Pine Drop.",
                     "Add 2 tsp of milk. The book is called Add 2 Cups.",
                     "The song is called Never Boil Milk.", "The song is called Heat Two Cups.",
                     "The film is called Star Coffee, then take the milk off the heat.",
                     "Do not stir. Cool completely before serving."] {
            #expect(SocialReader.removingCredit(step) == step)
        }
        let keep = "Add 1.5 tsp. Do not boil."
        #expect(SocialReader.removingCredit(keep + " The song is called Snow Moon.") == keep)
    }
}
#endif

#if DEBUG
import CoreGraphics
import CoreMedia

extension SocialDeviceReaderTests {
    @Test func movieRecognitionUsesTheDisplayedFrameWithinTheExistingPixelBudget() async throws {
        let landscape = CGSize(width: 1440, height: 810)
        let portrait = CGSize(width: 810, height: 1440)
        for (width, height) in [(1920, 1080), (1080, 1920), (1440, 810), (2160, 3840)] {
            let size = CGSize(width: width, height: height)
            for codec in [CMFormatDescription.MediaSubType.h264, .hevc] {
                let format = try CMFormatDescription(videoCodecType: codec, width: width, height: height)
                let rotations: [CGAffineTransform] = [
                    .identity, .init(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0),
                    .init(rotationAngle: .pi), .init(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: size.width)
                ]
                for (index, transform) in rotations.enumerated() {
                    let box = try await SocialMovieReader.recognitionFrameSize(publicPost: true, videoTracks: 1) {
                        (size, transform, [format])
                    }
                    let vertical = (height > width) == index.isMultiple(of: 2)
                    #expect(box == (vertical ? portrait : landscape))
                    #expect(box.width * box.height <= 1080 * 1080)
                }
            }
        }
    }

    @Test func movieRecognitionLeavesAmbiguousOrSmallerRendersAlone() async throws {
        let ordinary = CGSize(width: 1080, height: 1080)
        let size = CGSize(width: 1920, height: 1080)
        let hd = try CMFormatDescription(videoCodecType: .h264, width: 1920, height: 1080)
        let other = try CMFormatDescription(videoCodecType: .jpeg, width: 1920, height: 1080)
        func expectOrdinary(_ source: CGSize, _ transform: CGAffineTransform,
                            _ formats: [CMFormatDescription]) async throws {
            let box = try await SocialMovieReader.recognitionFrameSize(publicPost: true, videoTracks: 1) {
                (source, transform, formats)
            }
            #expect(box == ordinary)
        }
        for (width, height) in [(1280, 720), (540, 960), (1440, 1440), (1600, 1200), (1920, 800)] {
            let format = try CMFormatDescription(videoCodecType: .h264, width: width, height: height)
            try await expectOrdinary(CGSize(width: width, height: height), .identity, [format])
        }
        for width in [CGFloat.nan, .infinity, 0, -1920, 1920.5, 3840] {
            try await expectOrdinary(CGSize(width: width, height: 1080), .identity, [hd])
        }
        for transform: CGAffineTransform in [.init(scaleX: -1, y: 1), .init(scaleX: 2, y: 2),
                                             .init(translationX: 2, y: 6), .init(rotationAngle: .pi / 4), .init(translationX: .infinity, y: 0)] {
            try await expectOrdinary(size, transform, [hd])
        }
        for formats in [[], [hd, hd], [other]] {
            try await expectOrdinary(size, .identity, formats)
        }
        var anamorphic = CMFormatDescription.Extensions()
        anamorphic[.pixelAspectRatio] = .pixelAspectRatio(horizontalSpacing: 4, verticalSpacing: 3)
        var cropped = CMFormatDescription.Extensions()
        cropped[.cleanAperture] = .cleanAperture(width: 1600, height: 900, horizontalOffet: 0, verticalOffset: 0)
        var layered = CMFormatDescription.Extensions()
        layered[.hasLeftStereoEyeView] = .init(kCFBooleanTrue)
        for detail in [anamorphic, cropped, layered] {
            let format = try CMFormatDescription(videoCodecType: .hevc, width: 1920, height: 1080, extensions: detail)
            try await expectOrdinary(size, .identity, [format])
        }
        for (post, tracks) in [(false, 1), (true, 0), (true, 2)] {
            let box = try await SocialMovieReader.recognitionFrameSize(publicPost: post, videoTracks: tracks) {
                Issue.record("Unexpected metadata request")
                return (size, .identity, [hd])
            }
            #expect(box == (post ? ordinary : CGSize(width: 1280, height: 1280)))
        }
        let fallback = try await SocialMovieReader.recognitionFrameSize(publicPost: true, videoTracks: 1) {
            throw RecipeImportError.unreadable
        }
        #expect(fallback == ordinary)
        await #expect(throws: CancellationError.self) {
            _ = try await SocialMovieReader.recognitionFrameSize(publicPost: true, videoTracks: 1) {
                throw CancellationError()
            }
        }
    }
}
#endif
