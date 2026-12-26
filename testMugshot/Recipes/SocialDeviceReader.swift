#if DEBUG
import Foundation

/// One instance per explicitly shared URL. Reuse the page in the sheet, never
/// across owners, launches or shares. A disabled pilot does not start requests.
actor SocialDeviceReader {
    #if MUGSHOT_ON_DEVICE_POSTS
    static let enabled = true
    #else
    static let enabled = false
    #endif

    typealias Reading = SocialPostReader.Reading
    typealias Load = @Sendable (SocialPostLink) async throws -> SocialPublicPost
    typealias Inspect = @Sendable (SocialPublicPost) async throws -> SocialMovieReader.Result
    typealias Photo = @Sendable (URL, SocialPostLink) async throws -> Data
    typealias Subtitles = @Sendable (SocialPublicPost) async -> [SocialEvidence]
    typealias Cover = @Sendable (SocialPublicPost) async -> String?
    typealias VenueSearch = @MainActor @Sendable (String) async throws -> [SocialMapPlace]
    enum Activity: Equatable, Sendable {
        case opening, location, video, speech
        case scanning(done: Int, total: Int)
        case frames(done: Int, total: Int)
        case photos(done: Int, total: Int)
    }
    typealias Progress = @MainActor @Sendable (Activity) -> Void
    private let load: @Sendable (SocialPostLink, SocialPreviewCredit?, @Sendable () throws -> Void) async throws -> SocialPublicPost
    private let inspect: @Sendable (SocialPublicPost, Progress?) async throws -> SocialMovieReader.Result
    private let photo: Photo
    private let subtitles: Subtitles
    private let cover: Cover
    private let searchVenue: VenueSearch
    private let searchMixedUse: VenueSearch
    private let host: SocialHostEvidence?
    private let senderRejections: SocialReader.Rejections
    private struct Preview {
        let owner: String
        let link: String
        let post: SocialPublicPost
        let cues: [SocialEvidence]?
        let named: SocialCafe?
        let stops: [SocialCafe]
    }
    private var cached: Preview?

    init(host: SocialHostEvidence? = nil, http: SocialPostHTTP = SocialPostHTTP(),
         senderRejections: SocialReader.Rejections = .init()) {
        self.host = host
        self.senderRejections = senderRejections
        load = { try await http.post($0, matching: $1, check: $2) }
        photo = { try await http.photo($0, from: $1) }
        subtitles = { await http.cues($0) }
        cover = { post in
            guard let data = try? await http.cover(post), !Task.isCancelled else { return nil }
            return try? autoreleasepool { try SocialPostHTTP.slideText(data) }
        }
        searchVenue = { try await SocialMapLookup.search($0) }
        searchMixedUse = { try await SocialMapLookup.searchMixedUse($0) }
        inspect = { post, progress in
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("MugshotRead-" + UUID().uuidString + ".mp4")
            try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            defer { try? FileManager.default.removeItem(at: file) }
            try await http.download(post, to: file)
            try Task.checkCancellation()
            return try await SocialMovieReader.readPost(file, languageHint: post.languageHint, progress: progress)
        }
    }

    init(load: @escaping Load, host: SocialHostEvidence? = nil,
         senderRejections: SocialReader.Rejections = .init(),
         photo: @escaping Photo = { _, _ in throw RecipeImportError.unsupported },
         subtitles: @escaping Subtitles = { _ in [] }, cover: @escaping Cover = { _ in nil },
         searchVenue: @escaping VenueSearch = { _ in [] }, searchMixedUse: VenueSearch? = nil,
         inspect: @escaping Inspect) {
        self.load = { link, _, _ in try await load(link) }
        self.host = host
        self.senderRejections = senderRejections
        self.photo = photo
        self.subtitles = subtitles
        self.cover = cover
        self.searchVenue = searchVenue
        self.searchMixedUse = searchMixedUse ?? searchVenue
        self.inspect = { post, _ in try await inspect(post) }
    }

    func read(_ link: SocialPostLink, owner: String, inbox: RecipeInbox, finalOnly: Bool,
              matching prior: SocialPreviewCredit? = nil, progress: Progress? = nil) async throws -> Reading {
        @Sendable func check() throws {
            try Task.checkCancellation()
            guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
        }
        try check()
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        if let prior, !prior.valid(for: link.url.absoluteString) { throw RecipeImportError.unreadable }
        var loaded: SocialPublicPost
        guard cached == nil || (cached?.owner == owner && cached?.link == link.identity) else {
            cached = nil
            throw RecipeImportError.changedAccount
        }
        var timedCaption = cached?.cues
        var namedPreview = cached?.named
        var earlyStops = cached?.stops ?? []
        if let cached { loaded = cached.post }
        else {
            do {
                loaded = try await load(link, prior, check)
            } catch RecipeImportError.changedAccount {
                // Do not turn a failed owner check into a host-only preview
                // even if the same account is already active again.
                throw RecipeImportError.changedAccount
            } catch {
                try check()
                // Unverified host text cannot establish an earlier binding.
                guard prior == nil, !(error is CancellationError), let host else { throw error }
                var available = SocialReader.read(source: link.url.absoluteString, caption: host.caption,
                                                  supplemental: host.evidence)
                guard !available.isEmpty else { throw error }
                available.incomplete = true
                try check()
                return Reading(findings: available, stage: .details)
            }
        }
        cached = nil
        try check()
        let source = link.url.absoluteString
        guard loaded.credit.valid(for: source), loaded.credit.canonical == loaded.page.identity else {
            throw RecipeImportError.unsupported
        }
        // Also cover the in-memory preview and alternate loaders. Until the
        // creator matches, no place search or media work may start.
        if let prior, prior != loaded.credit { throw RecipeImportError.unreadable }
        if rejections(loaded, evidence: []).cafes {
            loaded.taggedCafe = nil
            loaded.venueToCheck = nil
            loaded.taggedCity = nil
        }
        // A place tag can refer to a district or a non-coffee business.
        // A failed supplemental lookup must never prevent reading the movie.
        if var venue = loaded.venueToCheck, loaded.permitsCafe(venue.name) {
            loaded.venueToCheck = nil
            let described = findings(loaded, source: source, evidence: [])
            let shopClue = SocialCafeTag.isShopName(venue.name) ||
                (" " + loaded.caption.placeWords + " ").contains(" " + venue.name.placeWords + " ")
            if (described.recipes.isEmpty || shopClue) &&
                described.cafes.allSatisfy({ $0.name.placeWords == venue.name.placeWords }) {
                await progress?(.location)
                try check()
                let results = try? await searchVenue(venue.query)
                try check()
                venue.resolve((results ?? []).filter {
                    $0.coffeeCategory && $0.name.placeWords == venue.name.placeWords
                })
                if !venue.choices.isEmpty { loaded.taggedCafe = venue }
            }
        }
        if let album = loaded.album {
            let result = try await readPhotos(album, post: loaded, source: source, owner: owner, inbox: inbox,
                                              progress: progress, check: check)
            try check()
            return result
        }
        var written = findings(loaded, source: source, evidence: [])
        if let namedPreview, written.isEmpty { written.cafes = [namedPreview] }
        let checkCounter = loaded.subtitles != nil && loaded.taggedCity != nil &&
            SocialVenueTimeline.describesCoffeeCounter(loaded.caption)
        if written.isEmpty, earlyStops.isEmpty, (!checkCounter || finalOnly || loaded.movie == nil),
           let cafe = try await cityCafe(loaded, evidence: [], progress: progress, check: check) {
            loaded.taggedCafe = cafe
            written.includeTaggedCafe(cafe)
        }
        // Timed captions can supply a measured drink even without a
        // location. They are a provisional reading until we see the film.
        let previewTrack = written.isEmpty && !finalOnly && loaded.movie != nil &&
            loaded.subtitles != nil && loaded.taggedCafe == nil
        if previewTrack {
            timedCaption = await subtitles(loaded)
            try check()
            if let timedCaption, !timedCaption.isEmpty, !rejections(loaded, evidence: timedCaption).cafes {
                let track = SocialPostEvidence(caption: loaded.caption, media: [], cues: timedCaption)
                let spoken = findings(loaded, source: source, evidence: track.blocks)
                if !track.truncated, !spoken.incomplete, spoken.cafes.isEmpty, spoken.recipes.count == 1,
                   let drink = spoken.recipes.first, drink.hasMeasuredParts, !drink.warnings.isEmpty {
                    written = spoken
                    written.captionRecipe = nil
                } else if spoken.recipes.isEmpty, SocialVenueTimeline.isTour(loaded.caption, track) {
                    // Give the reader a head start on long lists. Check a
                    // single batch, retaining only exact local matches for
                    // review while the complete video is still in flight.
                    let clues = Array(SocialVenueTimeline.candidates(loaded, track)
                        .filter { loaded.permitsCafe($0.name) }.prefix(3))
                    if clues.count > 1 {
                        let matches = try await stops(clues, owner: owner, inbox: inbox, progress: progress)
                            .filter { $0.choices.count == 1 }
                        try check()
                        if matches.count > 1 { earlyStops = matches }
                    }
                } else if spoken.isEmpty, checkCounter {
                    // For a venue with a coffee counter a tag may identify
                    // just the neighborhood. Reuse a single exact listing
                    // supported by both the author and the timed transcript.
                    let proposals = SocialVenueTimeline.candidates(loaded, track).filter {
                        $0.supportedByAuthor && $0.introduced && $0.mixedUse && loaded.permitsCafe($0.name)
                    }
                    if proposals.count == 1,
                       let match = try await stops(proposals, owner: owner, inbox: inbox, progress: progress).first,
                       match.choices.count == 1 || match.differentDistrict != nil {
                        try check()
                        namedPreview = match
                        written.cafes = [match]
                    }
                }
                if spoken.isEmpty, written.isEmpty, earlyStops.isEmpty,
                   let cafe = try await cityCafe(loaded, evidence: track.blocks, progress: progress, check: check,
                                                 introductionOnly: true), cafe.taggedMatch != nil {
                    loaded.taggedCafe = cafe
                    written.includeTaggedCafe(cafe)
                }
            }
        }
        let post = loaded
        let useful = !written.isEmpty && written.recipes.allSatisfy { draft in
            draft.hasMeasuredParts || (draft.multipleFromPost == true && draft.canSave &&
                draft.drink.hasMethod && draft.drink.items.contains { $0.amount != nil })
        }
        if useful || !earlyStops.isEmpty, !finalOnly, post.movie != nil {
            if !earlyStops.isEmpty { written.cafes = earlyStops }
            written.awaitingMedia = true
            cached = Preview(owner: owner, link: link.identity, post: post, cues: timedCaption,
                             named: namedPreview, stops: earlyStops)
            return Reading(findings: written, stage: .caption, rejected: rejections(post, evidence: timedCaption ?? []))
        }
        if post.movie != nil { await progress?(.video) }
        try check()
        let previous = timedCaption
        // A good caption is a fast first result. It cannot tell us whether
        // the creator also showed another shop or corrected a measurement.
        async let track = previous == nil && post.subtitles != nil ? subtitles(post) : previous ?? []
        async let image = post.cover != nil ? cover(post) : nil
        let result: SocialMovieReader.Result
        var speechOnly = [SocialEvidence]()
        do {
            guard post.movie != nil else { throw RecipeImportError.unavailable }
            result = try await inspect(post, progress)
            guard result.framesDecoded > 0 else {
                speechOnly = result.evidence.filter { $0.kind == .speech }
                written.incomplete = written.incomplete || result.incomplete
                throw RecipeImportError.unreadable
            }
        } catch {
            try check()
            if error is CancellationError { throw error }
            let other = await SocialPostEvidence(caption: post.caption, media: speechOnly, cues: track,
                                                 cover: image, description: post.accessibilityText)
            try check()
            // A missing movie cannot make a dropped description or cue
            // trustworthy, even if no readable supplemental block remains.
            written.incomplete = written.incomplete || other.truncated
            if !other.blocks.isEmpty {
                var partial = findings(post, source: source, evidence: other.blocks)
                let rejected = rejections(post, evidence: other.blocks)
                partial = try await resolveVenues(in: partial, post: post, written: written, observations: other,
                                                  rejected: rejected, preview: earlyStops, named: namedPreview,
                                                  owner: owner, inbox: inbox, progress: progress, check: check)
                try check()
                if !rejected.isEmpty {
                    partial.incomplete = true
                    return Reading(findings: partial, stage: .details, rejected: rejected)
                }
                if !partial.isEmpty, !useful || !other.audio.isEmpty || partial.cafes.count > written.cafes.count ||
                    partial.recipes.count > written.recipes.count || partial.recipes.map(\.warnings) != written.recipes.map(\.warnings) {
                    partial.incomplete = true
                    return Reading(findings: partial, stage: .details)
                }
            }
            if !earlyStops.isEmpty {
                written.cafes = earlyStops
                written.incomplete = true
                return Reading(findings: written, stage: .details)
            }
            guard useful else { throw error }
            return Reading(findings: written, stage: .captionOnly)
        }
        let observations = await SocialPostEvidence(caption: post.caption, media: result.evidence, cues: track,
                                                     cover: image, description: post.accessibilityText)
        try check()
        let extra = observations.blocks
        let rejected = rejections(post, evidence: extra)
        var findings = self.findings(post, source: source, evidence: extra)
        if findings.isEmpty && !observations.subtitles.isEmpty && !observations.audio.isEmpty {
            // A machine translation can obscure the original narration.
            let local = SocialPostEvidence(caption: post.caption, media: result.evidence, cues: [])
            findings = self.findings(post, source: source, evidence: local.blocks)
            rejected.apply(to: &findings)
        }
        if !useful && (!findings.cafes.isEmpty || findings.recipes.contains(where: \.isCompleteForSocialSave)) {
            findings.incomplete = true
        }
        findings = try await resolveVenues(in: findings, post: post, written: written, observations: observations,
                                            rejected: rejected, preview: earlyStops, named: namedPreview,
                                            owner: owner, inbox: inbox, progress: progress, check: check)
        findings.incomplete = findings.incomplete || result.incomplete || observations.truncated
        var signs = [String: String]()
        for place in findings.cafes {
            if let details = SocialPostReader.Post.sign(for: place.name, in: observations.frames) {
                signs[place.name] = details
            } else if place.tag?.cityOnly == true || place.requiresLocationConfirmation == true {
                let name = " " + place.name.placeWords + " "
                if let frame = observations.frames.first(where: { (" " + $0.text.placeWords + " ").contains(name) }) {
                    signs[place.name] = String(format: "Name on screen · %d:%02d", frame.position / 60, frame.position % 60)
                }
            }
        }
        try check()
        let stage: Reading.Stage = (result.incomplete || observations.truncated) ? .partial :
            result.speechUnavailable && observations.subtitles.isEmpty ? .frames : .video
        return Reading(findings: findings, stage: stage, signs: signs, rejected: rejected)
    }

    /// The same venue rules apply to a full movie and a verified transcript
    /// whose movie could not be opened. Frame labels are added only by the
    /// caller that decoded real frames.
    private func resolveVenues(in parsed: SocialFindings, post: SocialPublicPost, written: SocialFindings,
                               observations: SocialPostEvidence, rejected: SocialReader.Rejections,
                               preview earlyStops: [SocialCafe], named namedPreview: SocialCafe?,
                               owner: String, inbox: RecipeInbox, progress: Progress?,
                               check: () throws -> Void) async throws -> SocialFindings {
        var findings = parsed
        let extra = observations.blocks
        let tour = SocialVenueTimeline.isTour(post.caption, observations)
        if rejected.cafes {
            findings.cafes = []
        } else if let namedPreview, !tour {
            if !findings.cafes.contains(where: { $0.name.placeWords == namedPreview.name.placeWords }) {
                findings.cafes.insert(namedPreview, at: 0)
            }
        } else if written.cafes.count == 1, let storefront = written.cafes.first, storefront.tag != nil, !tour {
            // An unrelated sign, the name of an event or a sponsor's logo
            // cannot displace the storefront the creator actually tagged.
            if storefront.tag?.cityOnly == true && storefront.tag?.street.isEmpty == true && findings.recipes.isEmpty {
                let merged = SocialVenueTimeline.mergingPins(findings.cafes, from: extra, written: [storefront],
                                                             supported: [], candidates: [])
                findings.cafes = Array(merged.prefix(24))
                findings.incomplete = findings.incomplete || merged.count > 24
            } else {
                findings.cafes = [storefront]
            }
        } else if (findings.recipes.isEmpty || findings.cafes.isEmpty) && !tour && written.cafes.isEmpty,
                  let named = try await cityCafe(post, evidence: offeredDetails(post) + extra,
                                                 progress: progress, check: check, introductionOnly: true) {
            findings.cafes = [named]
        } else if (findings.recipes.isEmpty || tour) && (written.cafes.isEmpty || tour) {
            let candidates = SocialVenueTimeline.candidates(post, observations).filter { clue in
                post.permitsCafe(clue.name) && !written.cafes.contains { $0.name.placeWords == clue.name.placeWords }
            }
            let supported = try await stops(candidates, owner: owner, inbox: inbox, progress: progress,
                                            preview: earlyStops)
            try check()
            if !supported.isEmpty {
                let merged = SocialVenueTimeline.mergingPins(findings.cafes, from: extra, written: written.cafes,
                                                             supported: supported, candidates: candidates)
                findings.cafes = Array(merged.prefix(24))
                findings.incomplete = findings.incomplete || supported.count != candidates.count || merged.count > 24
            } else if findings.isEmpty,
                      let shop = try await cityCafe(post, evidence: extra, progress: progress, check: check) {
                findings.includeTaggedCafe(shop)
            }
        }
        if !rejected.cafes, !findings.cafes.isEmpty,
           let tagged = post.taggedCafe, !findings.cafes.contains(where: { $0.name.placeWords == tagged.name.placeWords }),
           SocialVenueTimeline.mentions(tagged, in: extra) {
            if findings.cafes.count < 24 { findings.cafes.append(tagged) }
            else { findings.incomplete = true }
        }
        if !rejected.cafes, findings.cafes.isEmpty, !tour,
           post.taggedCity == nil, post.taggedCafe == nil,
           let shop = SocialCafeTag.unlocatedShop(caption: post.caption, evidence: offeredDetails(post) + extra),
           !findings.recipes.contains(where: { $0.drink.name.placeWords == shop.name.placeWords }) {
            // No city means no implicit device-local directory search.
            // A name can still be useful in the private review.
            findings.cafes = [shop]
        }
        if !rejected.cafes, !tour, findings.cafes.count == 1,
           let result = findings.cafes.first, !result.city.isEmpty,
           result.area.isEmpty || result.tag?.street.isEmpty != false,
           !parsed.cafes.contains(result) {
            SocialVenueTimeline.refine(&findings, post: post, evidence: extra)
        }
        findings.cafes.removeAll { !post.permitsCafe($0.name) }
        return findings
    }

    /// Check a bounded number of extracted names in parallel. Each result
    /// stays associated with its original timestamp even if requests finish
    /// out of order. No neighboring dialogue, link or handle leaves the device.
    private func stops(_ clues: [SocialVenueTimeline.Candidate], owner: String, inbox: RecipeInbox,
                       progress: Progress?, preview: [SocialCafe] = []) async throws -> [SocialCafe] {
        guard !clues.isEmpty else { return [] }
        let limit = min(24, clues.count)
        await progress?(.location)
        return try await withThrowingTaskGroup(of: (Int, SocialCafe?).self) { group in
            var found = [Int: SocialCafe]()
            var next = 0
            var active = 0
            while next < limit || active > 0 {
                try Task.checkCancellation()
                while next < limit && active < 3 {
                    let index = next
                    let item = clues[index]
                    if let verified = preview.first(where: { $0.query.placeWords == item.clue.query.placeWords }),
                       let match = item.checked(verified.choices), !match.choices.isEmpty {
                        found[index] = match
                        next += 1
                        continue
                    }
                    let search = item.mixedUse ? searchMixedUse : searchVenue
                    group.addTask {
                        try Task.checkCancellation()
                        guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                        var places = item.city.isEmpty ? nil : try? await search(item.clue.query)
                        if item.canSearchCategory, places?.isEmpty != false {
                            try Task.checkCancellation()
                            guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                            var expanded = item.clue
                            expanded.name += " Coffee"
                            if let more = try? await search(expanded.query) { places = more }
                        }
                        try Task.checkCancellation()
                        guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                        return (index, item.checked(places))
                    }
                    next += 1
                    active += 1
                }
                guard let (index, cafe) = try await group.next() else { break }
                found[index] = cafe
                active -= 1
            }
            var seen = Set<String>()
            return (0..<limit).compactMap { found[$0] }.filter { seen.insert($0.query.placeWords).inserted }
        }
    }

    /// Search only for an extracted business name and a locality from
    /// this same public post. Keep the results so the sheet needn't repeat
    /// the query. Even one exact address requires an explicit confirmation.
    private func cityCafe(_ post: SocialPublicPost, evidence: [SocialEvidence],
                          progress: Progress?, check: () throws -> Void, introductionOnly: Bool = false) async throws -> SocialCafe? {
        guard post.taggedCafe == nil, !senderRejections.cafes, !SocialReader.describesFiction(post.caption, evidence),
              var shop = SocialCafeTag.locationClue(post.taggedCity, caption: post.caption,
                                                    evidence: evidence, introductionOnly: introductionOnly),
              post.permitsCafe(shop.name)
        else { return nil }
        await progress?(.location)
        try check()
        let matches = try? await searchVenue(shop.query)
        try check()
        shop.resolve(matches ?? [])
        return shop.choices.isEmpty ? nil : shop
    }

    /// Read consecutive pairs to overlap transfers, then run Vision on one
    /// image at a time. Neither photo bytes nor slide text enter the inbox.
    private func readPhotos(_ album: SocialPublicPost.Album, post: SocialPublicPost, source: String, owner: String, inbox: RecipeInbox,
                            progress: Progress?, check: () throws -> Void) async throws -> Reading {
        let pages = album.pages
        guard (1...10).contains(pages.count), post.movie == nil else { throw RecipeImportError.unsupported }
        let fetch = photo
        @Sendable func loadPage(_ index: Int) async -> Result<Data, Error>? {
            guard index < pages.count else { return nil }
            do {
                try Task.checkCancellation()
                guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                guard let url = pages[index] else { throw RecipeImportError.unavailable }
                return .success(try await fetch(url, post.page))
            } catch { return .failure(error) }
        }
        let deadline = ContinuousClock.now + .seconds(24)
        var evidence: [SocialEvidence] = []
        var checked = 0
        var failure: Error?
        for first in stride(from: 0, to: pages.count, by: 2) {
            try check()
            if ContinuousClock.now >= deadline { break }
            await progress?(.photos(done: first, total: pages.count))
            try check()
            async let second = loadPage(first + 1)
            for offset in 0...1 {
                let index = first + offset
                guard index < pages.count else { break }
                let result = offset == 0 ? await loadPage(first) : await second
                try check()
                do {
                    guard let data = try result?.get() else { throw RecipeImportError.unavailable }
                    let text = try autoreleasepool { try SocialPostHTTP.slideText(data) }
                    guard text.utf8.count <= 3200 else { throw RecipeImportError.tooLarge }
                    checked += 1
                    if !text.isEmpty { evidence.append(.init(kind: .slide, position: index + 1, text: text)) }
                } catch {
                    try check()
                    failure = error
                }
                if offset == 0 { await progress?(.photos(done: index + 1, total: pages.count)) }
            }
        }
        try check()
        // Fill a gap at the slide's original position. Descriptions that
        // accompany readable pictures are separate clues, never extra pages.
        var descriptions = [SocialEvidence]()
        var filledGap = false
        for index in pages.indices {
            guard let text = album.altText(at: index) else { continue }
            let page = index + 1
            if let observed = evidence.first(where: { $0.position == page }) {
                if observed.text != text { descriptions.append(.init(kind: .frame, position: page, text: text)) }
            } else {
                filledGap = true
                evidence.append(.init(kind: .slide, position: page, text: text))
            }
        }
        if filledGap { evidence.sort { $0.position < $1.position } }
        let details = evidence + descriptions
        let rejected = rejections(post, evidence: details)
        var found = findings(post, source: source, evidence: evidence, supporting: descriptions)
        if !rejected.cafes && !details.isEmpty {
            // A photo sequence may be a tour or have both a drink and a
            // shop. Preserve card boundaries. A page number is never shown
            // as a time or represented as a decoded video frame.
            let cards = details.map { SocialEvidence(kind: .frame, position: $0.position, text: $0.text) }
            let albumEvidence = SocialPostEvidence(caption: post.caption, media: cards, cues: [])
            let written = findings(post, source: source, evidence: [])
            found = try await resolveVenues(in: found, post: post, written: written, observations: albumEvidence,
                                            rejected: rejected, preview: [], named: nil, owner: owner, inbox: inbox,
                                            progress: progress, check: check)
            try check()
            found.incomplete = found.incomplete || albumEvidence.truncated
        }
        guard checked > 0 else {
            guard !found.isEmpty else { throw failure ?? RecipeImportError.unavailable }
            found.incomplete = true
            return Reading(findings: found, stage: filledGap ? .details : .captionOnly, rejected: rejected)
        }
        let partial = album.truncated || checked != pages.count || filledGap
        found.incomplete = found.incomplete || partial
        return Reading(findings: found, stage: partial ? .partial : .photos, rejected: rejected)
    }

    private func offeredDetails(_ post: SocialPublicPost) -> [SocialEvidence] {
        var details = host?.evidence ?? []
        let offered = host?.caption.recipeTrim ?? ""
        if !offered.isEmpty && !post.caption.contains(offered) && offered.utf8.count <= 8192 {
            details.insert(.init(kind: .frame, position: 0, text: offered), at: 0)
        }
        return details
    }

    private func rejections(_ post: SocialPublicPost, evidence: [SocialEvidence]) -> SocialReader.Rejections {
        let current = SocialReader.rejections(post.caption, evidence + offeredDetails(post))
        return .init(recipes: senderRejections.recipes || current.recipes,
                     cafes: senderRejections.cafes || current.cafes)
    }

    private func findings(_ post: SocialPublicPost, source: String, evidence: [SocialEvidence],
                          supporting: [SocialEvidence] = []) -> SocialFindings {
        let details = offeredDetails(post) + supporting
        let combined = details + evidence
        // A host thumbnail is often numbered 1 too. First interpret the
        // verified sequence without adding a synthetic first slide.
        let album = post.album != nil && !evidence.isEmpty && !details.isEmpty
        var result = SocialReader.read(source: source, caption: post.caption, supplemental: album ? evidence : combined)
        if album {
            let other = SocialReader.read(source: source, caption: post.caption, supplemental: details)
            if result.isEmpty {
                result = other
                result.incomplete = true
            } else {
                // Corrections from the host can apply to one card in
                // a collection. Compare without adding a synthetic slide.
                SocialRecipeDrafts.checkReadings(in: &result, evidence: details)
                for var place in other.cafes where !result.cafes.contains(where: { $0.query.placeWords == place.query.placeWords }) {
                    guard result.cafes.count < 24 else { result.incomplete = true; break }
                    place.requiresLocationConfirmation = true
                    result.cafes.append(place)
                }
            }
        }
        if combined.count > SocialEvidence.blockLimit || (!details.isEmpty && host?.incomplete == true) { result.incomplete = true }
        if result.isEmpty, let host, !details.isEmpty {
            result = SocialReader.read(source: source, caption: host.caption, supplemental: host.evidence)
            result.incomplete = true
        }
        if let tagged = post.taggedCafe {
            result.includeTaggedCafe(tagged)
            // A public shop tag can coexist with a recipe. Offer it as
            // a separate, unselected row. Do not infer a recipe's origin
            // or a venue from a city tag, a handle or an unrelated ad.
            if !result.recipes.isEmpty, result.cafes.isEmpty, let tag = tagged.tag, tag.cityOnly != true,
               !post.caption.recipeContains(#"\b(?:paid partnership|sponsored by|presented by|promo code)\b"#),
               !result.recipes.contains(where: { $0.drink.name.placeWords == tagged.name.placeWords }) {
                var proposed = tagged
                proposed.requiresLocationConfirmation = true
                proposed.selectedID = nil
                result.cafes = [proposed]
            }
        }
        // The fallback and platform tag must honor the original post, too.
        if !details.isEmpty || post.taggedCafe != nil { rejections(post, evidence: evidence + supporting).apply(to: &result) }
        if let town = post.taggedCity, result.cafes.count == 1, var listing = result.cafes.first,
           listing.tag == nil, listing.area.isEmpty, !listing.city.isEmpty,
           listing.city.townKey != town.townKey,
           post.caption.recipeContains(#"(?:\blocation\s*:|📍)"#),
           (" " + post.caption.placeWords + " ").contains(" " + listing.name.placeWords + " " + listing.city.placeWords + " ") {
            // A caption may supply a neighborhood while the tag provides
            // the city. Retain both for search, requiring an explicit choice.
            listing.area = listing.city
            listing.city = town
            listing.requiresLocationConfirmation = true
            result.cafes = [listing]
        }
        SocialVenueTimeline.refine(&result, post: post, evidence: combined)
        senderRejections.apply(to: &result)
        result.cafes.removeAll { !post.permitsCafe($0.name) }
        result.credit = post.credit
        for index in result.recipes.indices { result.recipes[index].creator = post.credit.handle }
        return result
    }

}
#endif
