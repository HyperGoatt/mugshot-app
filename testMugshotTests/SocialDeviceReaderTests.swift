#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialDeviceReaderTests {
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
                "Our next latte is at Cafe Blue Finch on Oak Street in Pine Harbour. A great morning."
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

    @Test func cityTitlesGetTheOpeningSecondsAndTheEndWithinTheOriginalFrameLimit() throws {
        for duration in [0.25, 12, 23.8, 24.01, 45.4, 90, 120] {
            let frames = try SocialMovieReader.postTimes(for: duration, lookForTitle: true)
            #expect(frames.count <= 24 && frames.first == 0)
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0 < $1 })
            if duration > 24 {
                #expect(Array(frames.prefix(7)) == [0, 0.5, 1.5, 2.5, 3.5, 4.5, 5.5])
                #expect(abs((frames.last ?? 0) - (duration - 0.25)) < 0.001)
                let normal = try SocialMovieReader.postTimes(for: duration, lookForTitle: false)
                #expect(normal.count == 24 && normal[1] > 1)
            }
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

    @Test func timedTextRequiresBoundedEnglishCuesOnAnEligibleClip() throws {
        func check(_ address: String, language: String = "eng-US", seconds: Int = 30, size: Int = 200) throws -> URL? {
            let track: Fields = ["Format": "webvtt", "Url": address, "LanguageCodeName": language, "Size": "\(size)"]
            return try tiktok(["video": ["duration": seconds, "playAddr": movie, "subtitleInfos": [track]]]).subtitles
        }
        #expect(try check(movie) != nil)
        #expect(try check(image) == nil)
        #expect(try check(movie, language: "spa") == nil)
        #expect(try check(movie, seconds: 121) == nil)
        #expect(try check(movie, size: 65_537) == nil)
        let start = "WEBVTT\n\n00:00:00.500 --> 00:00:03.000\n"
        let valid = start + "Add water.\n\n2\n00:03.000 --> 00:06.500\nMash\nthe fruit.\n"
        #expect(SocialPostHTTP.cueText(Data(valid.utf8)) == "Add water. Mash the fruit.")
        #expect(SocialPostHTTP.cueText(Data(valid.replacingOccurrences(of: "\n", with: "\r\n").utf8)) == "Add water. Mash the fruit.")
        for malformed in ["<html>", "WEBVTT", "WEBVTT\n\nno times", start + "https://example.com",
                          start + "<img src='x'>", valid.replacingOccurrences(of: "06.500", with: "01.000"),
                          valid.replacingOccurrences(of: "00:06", with: "03:06"), start + String(repeating: "a", count: 70_000)] {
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
                                         latitude: 45, longitude: -121, coffeeCategory: true)
            var nextDoor = correct
            nextDoor.address = "Birch Lane 270, Forest Hill, RC"
            var wrongArea = correct
            wrongArea.address = "Birch Lane 27, West End, RC"
            var unrelated = correct
            unrelated.coffeeCategory = false
            cafe.resolve([nextDoor, wrongArea, unrelated, correct])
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
        let oversized = try tiktok(["video": ["duration": 121, "playAddr": movie]])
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
        ticket.finishConfirmedVideo(.init(findings: altered, stage: .frames))
        #expect(ticket.valid && ticket.action == .review && ticket.readOnDevice == nil)
        #expect(ticket.findings.recipes.first?.drink.items.first?.amount != 99)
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
        let valid = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in narration },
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
        let failed = SocialDeviceReader(load: { _ in clip }, subtitles: { _ in narration },
                                        inspect: { _ in .init(evidence: [title], framesDecoded: 0) })
        await #expect(throws: RecipeImportError.self) {
            try await failed.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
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
}
#endif
