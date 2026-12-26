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
            let query = [name, street, district, "Long Mill"].filter { !$0.isEmpty }.joined(separator: ", ")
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
}
#endif
