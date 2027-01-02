#if DEBUG
import Foundation
import OSLog

/// Both the app and extension report elapsed time locally. A closed list
/// keeps URLs, owner identifiers, errors and post details out of diagnostics.
struct SocialReadInterval: Sendable {
    enum Stage: String, Sendable {
        case page, cover, subtitles, download, scanning, frames, speech, album
    }
    private static let logger = Logger(subsystem: "co.mugshot.app", category: "Performance")
    private let stage: Stage
    private let start = ContinuousClock.now
    init(_ stage: Stage) { self.stage = stage }
    func finish() {
        let elapsed = start.duration(to: .now).components
        let milliseconds = elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
        Self.logger.info("metric=social.\(stage.rawValue, privacy: .public) duration_ms=\(milliseconds, privacy: .public)")
    }
}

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
    typealias EvidenceDelivery = @Sendable ([SocialReadingInput], SocialPreviewCredit) async -> Void

    /// A request-local scratchpad. Access stays on this reader's actor,
    /// including when another read starts while the first one awaits Maps.
    /// The cached caption preview never retains images or a callback.
    private final class Capture {
        let includeImages: Bool
        init(includeImages: Bool) { self.includeImages = includeImages }
        var media = [SocialEvidence]()
        var images = [Int: Data]()
    }
    private let inspect: @Sendable (SocialPublicPost, Bool, Progress?) async throws -> SocialMovieReader.Result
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
        load = { link, credit, check in
            let timer = SocialReadInterval(.page)
            defer { timer.finish() }
            return try await http.post(link, matching: credit, check: check)
        }
        photo = { try await http.photo($0, from: $1) }
        subtitles = { post in
            let timer = SocialReadInterval(.subtitles)
            defer { timer.finish() }
            return await http.cues(post)
        }
        cover = { post in
            let timer = SocialReadInterval(.cover)
            defer { timer.finish() }
            guard let data = try? await http.cover(post), !Task.isCancelled else { return nil }
            return try? autoreleasepool {
                try SocialPostHTTP.slideText(data) { image, _ in
                    SocialPosterSamples.active?.offer(image, at: .creator)
                }
            }
        }
        searchVenue = { try await SocialMapLookup.search($0) }
        searchMixedUse = { try await SocialMapLookup.searchMixedUse($0) }
        inspect = { post, collect, progress in
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("MugshotRead-" + UUID().uuidString + ".mp4")
            try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                let timer = SocialReadInterval(.download)
                defer { timer.finish() }
                try await http.download(post, to: file)
            }
            try Task.checkCancellation()
            return try await SocialMovieReader.readPost(file, languageHint: post.languageHint,
                                                        includeImages: collect, progress: progress)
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
        self.inspect = { post, _, _ in try await inspect(post) }
    }

    /// One lookup per search mode and exact query during this invocation.
    /// A tour can ask about two streets at once with the same safe query.
    /// Share the response, including an empty result or a connection error,
    /// but let each caller evaluate its own branch and ownership checks.
    private actor Directory {
        private struct Query: Hashable {
            let terms: String
            let mixedUse: Bool
        }
        private typealias Response = [SocialMapPlace]?
        private var completed = [Query: Result<Response, Error>]()
        private var waiting = [Query: [CheckedContinuation<Response, Error>]]()
        private(set) var omittedSupplement = false

        func lookup(_ terms: String, mixedUse: Bool = false, supplement: Bool = false,
                    using search: VenueSearch) async throws -> [SocialMapPlace]? {
            try Task.checkCancellation()
            let key = Query(terms: terms, mixedUse: mixedUse)
            if let result = completed[key] { return try result.get() }
            if waiting[key] != nil {
                return try await withCheckedThrowingContinuation { waiting[key, default: []].append($0) }
            }
            // Late evidence shares the visit budget. An already checked
            // name can still use the answer above when the list is full.
            if supplement, completed.count + waiting.count >= 24 {
                omittedSupplement = true
                return nil
            }
            waiting[key] = []
            let result: Result<Response, Error>
            do { result = .success(try await search(terms)) }
            catch {
                // Providers can report cancellation before the parent
                // notices. Never convert that signal into an offline clue.
                result = SocialTicket.isReadCancellation(error) ? .failure(error) : .success(nil)
            }
            completed[key] = result
            for other in waiting.removeValue(forKey: key) ?? [] { other.resume(with: result) }
            return try result.get()
        }
    }

    func read(_ link: SocialPostLink, owner: String, inbox: RecipeInbox, finalOnly: Bool,
              matching prior: SocialPreviewCredit? = nil, attempt: SocialTicket? = nil,
              progress: Progress? = nil) async throws -> Reading {
        try await read(link, owner: owner, inbox: inbox, finalOnly: finalOnly, matching: prior,
                       attempt: attempt, evidence: nil, progress: progress)
    }

    func read(_ link: SocialPostLink, owner: String, inbox: RecipeInbox, finalOnly: Bool,
              matching prior: SocialPreviewCredit? = nil, attempt: SocialTicket? = nil,
              evidence: EvidenceDelivery?, progress: Progress? = nil) async throws -> Reading {
        @Sendable func check() throws {
            try Task.checkCancellation()
            guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
        }
        try check()
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        if let attempt {
            guard attempt.owner == owner, attempt.source == link.url.absoluteString,
                  attempt.findings.credit == prior else { throw RecipeImportError.changedAccount }
        }
        if let prior, !prior.valid(for: link.url.absoluteString) { throw RecipeImportError.unreadable }
        let loaded: SocialPublicPost
        guard cached == nil || (cached?.owner == owner && cached?.link == link.identity) else {
            cached = nil
            throw RecipeImportError.changedAccount
        }
        let preview = cached
        if let preview { loaded = preview.post }
        else {
            do {
                loaded = try await load(link, prior, check)
            } catch {
                try check()
                if SocialTicket.isReadCancellation(error) { throw error }
                // Unverified host text cannot establish an earlier binding.
                guard prior == nil, let host else { throw error }
                var available = host.read(source: link.url.absoluteString)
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
        do {
            // The caller also checks account, consent and revision immediately
            // before upload. Skip JPEG encoding for device-only, guest and
            // withdrawn shares, including a veto only the sender provided.
            let eligible = evidence != nil && owner.hasPrefix("user.") && UUID(uuidString: String(owner.dropFirst(5))) != nil &&
                senderRejections.isEmpty && rejections(loaded, evidence: []).isEmpty
            let capture = Capture(includeImages: eligible)
            var reading = try await readVerified(loaded, preview: preview, link: link, owner: owner, inbox: inbox,
                                                 finalOnly: finalOnly, attempt: attempt, capture: capture,
                                                 progress: progress, check: check)
            // Explain the actual sources even for device-only reads. Never
            // infer a spoken detail merely from the presence of a movie.
            var channels = Set(capture.media.filter { $0.channel != .noticeOnly && !$0.text.isEmpty }.map {
                $0.isSupportingDetail ? "description" : ($0.channel == .timed ? "subtitle" : $0.kind.rawValue)
            })
            if !loaded.caption.isEmpty { channels.insert("caption") }
            if loaded.taggedCafe != nil || loaded.taggedCity != nil { channels.insert("location") }
            reading.observedChannels = channels.sorted()
            // Do not revive withdrawn recommendations, private places or a
            // disputed address using the same media through another reader.
            guard eligible, let evidence, reading.stage != .caption,
                  reading.rejected.isEmpty, loaded.secondaryRejections.isEmpty else { return reading }
            try check()
            let location = (loaded.taggedCafe ?? loaded.venueToCheck)?.directoryQuery ?? loaded.taggedCity
            let input = SocialReadingInput.publicPost(caption: loaded.caption, location: location,
                                                      media: capture.media, images: capture.images,
                                                      slides: loaded.album != nil)
            try check()
            if !input.isEmpty {
                reading.packetProof = try SocialAssistState.proof(input)
                await evidence(input, loaded.credit)
            }
            try check()
            return reading
        } catch {
            // A directory provider or the movie can stop after the page
            // established the destination. A cancelled task owns no result.
            guard finalOnly, let pause = attempt?.providerPause(error, verified: loaded.credit) else { throw error }
            try check()
            throw pause
        }
    }

    private func readVerified(_ verified: SocialPublicPost, preview: Preview?, link: SocialPostLink, owner: String,
                              inbox: RecipeInbox, finalOnly: Bool, attempt: SocialTicket?, capture: Capture?,
                              progress: Progress?, check: @Sendable () throws -> Void) async throws -> Reading {
        var loaded = verified
        var timedCaption = preview?.cues
        var namedPreview = preview?.named
        var earlyStops = preview?.stops ?? []
        let source = link.url.absoluteString
        let directory = Directory()
        // A creator can put a request to withhold the locations in the
        // subtitle track while naming the shops in the caption or tag.
        // Check that small track before handing any such places to Maps.
        // A recipe without a place can still preview immediately.
        var captionPreview: SocialFindings?
        if timedCaption == nil, loaded.subtitles != nil, loaded.album == nil,
           !rejections(loaded, evidence: []).cafes {
            let hasLocation = loaded.taggedCafe != nil || loaded.venueToCheck != nil || loaded.taggedCity != nil
            if !hasLocation { captionPreview = findings(loaded, source: source, evidence: []) }
            if hasLocation || captionPreview?.cafes.isEmpty == false {
                timedCaption = await subtitles(loaded)
                try check()
                if let timedCaption, !timedCaption.isEmpty, rejections(loaded, evidence: timedCaption).cafes {
                    loaded.secondaryRejections.cafes = true
                    captionPreview = nil
                }
            }
        }
        let priorNotices = rejections(loaded, evidence: timedCaption ?? [])
        loaded = loaded.checkingTitles(priorNotices)
        if priorNotices.cafes {
            loaded.taggedCafe = nil
            loaded.venueToCheck = nil
            loaded.taggedCity = nil
        }
        // A place tag can refer to a district or a non-coffee business.
        // A failed supplemental lookup must never prevent reading the movie.
        if var venue = loaded.venueToCheck, loaded.permitsCafe(venue.name), let terms = venue.directoryQuery {
            loaded.venueToCheck = nil
            let described = findings(loaded, source: source, evidence: [])
            let shopClue = SocialCafeTag.isShopName(venue.name) ||
                (" " + loaded.caption.placeWords + " ").contains(" " + venue.name.placeWords + " ")
            if (described.recipes.isEmpty || shopClue) &&
                described.cafes.allSatisfy({ $0.name.placeWords == venue.name.placeWords }) {
                await progress?(.location)
                try check()
                let results = try await directory.lookup(terms, using: searchVenue)
                try check()
                venue.resolve((results ?? []).filter {
                    $0.coffeeCategory && $0.name.placeWords == venue.name.placeWords
                })
                if !venue.choices.isEmpty { loaded.taggedCafe = venue }
            }
        }
        if let album = loaded.album {
            do {
                let result = try await readPhotos(directory, album, post: loaded, source: source, owner: owner, inbox: inbox,
                                                  capture: capture, progress: progress, check: check)
                try check()
                return result
            } catch {
                try check()
                throw attempt?.failedMedia(error, verified: loaded.credit) ?? error
            }
        }
        var written = captionPreview ?? findings(loaded, source: source, evidence: [])
        // If we checked a track for a location, honor its other
        // warnings before showing the caption. Keep the printed amounts.
        priorNotices.apply(to: &written)
        if !finalOnly, loaded.movie != nil, !written.recipes.isEmpty,
           let timedCaption, !timedCaption.isEmpty {
            let track = SocialPostEvidence(caption: loaded.caption, media: [], cues: timedCaption)
            SocialRecipeDrafts.checkReadings(in: &written, evidence: track.blocks, caption: loaded.caption)
            written.incomplete = written.incomplete || track.truncated
        }
        if let namedPreview, written.isEmpty { written.cafes = [namedPreview] }
        let checkCounter = loaded.subtitles != nil && loaded.taggedCity != nil &&
            SocialVenueTimeline.describesCoffeeCounter(loaded.caption)
        if written.isEmpty, earlyStops.isEmpty, (!checkCounter || finalOnly || loaded.movie == nil),
           let cafe = try await cityCafe(directory, loaded, evidence: [], progress: progress, check: check) {
            loaded.taggedCafe = cafe
            written.includeTaggedCafe(cafe)
        }
        // Timed captions can supply a measured drink even without a
        // location. They are a provisional reading until we see the film.
        let previewTrack = written.isEmpty && !finalOnly && loaded.movie != nil &&
            loaded.subtitles != nil && loaded.taggedCafe == nil
        var waitForMethod = false
        if previewTrack {
            if timedCaption == nil { timedCaption = await subtitles(loaded) }
            try check()
            if let timedCaption, !timedCaption.isEmpty {
                // A venue veto must not delay a separately measured drink.
                let track = SocialPostEvidence(caption: loaded.caption, media: [], cues: timedCaption)
                let rejected = rejections(loaded, evidence: track.blocks).including(track.notices)
                loaded = loaded.checkingTitles(rejected)
                let spoken = findings(loaded, source: source, evidence: track.blocks)
                if !rejected.recipes, !track.truncated, !spoken.incomplete, spoken.cafes.isEmpty, spoken.recipes.count == 1,
                   let drink = spoken.recipes.first, drink.hasMeasuredParts, !drink.warnings.isEmpty {
                    written = spoken
                    written.captionRecipe = nil
                    // A repeated subtitle can make a direction double as the
                    // last ingredient. Keep it available for a failed movie,
                    // but wait for the complete tracks before binding the row.
                    if loaded.caption.isEmpty, SocialRecipeDrafts.beginsMeasurement(drink.drink.name),
                       track.blocks.contains(where: { $0.text.placeWords.hasPrefix(drink.drink.name.placeWords + " ") }) {
                        // Wait for a title from the film before binding the
                        // first measured portion as the drink name.
                        waitForMethod = true
                    } else if let split = SocialRecipeDrafts.separatedSpokenList(loaded.caption, track.blocks) {
                        let lines = split.flatMap { $0.text.split(whereSeparator: \.isNewline) }
                            .map { " " + String($0).placeWords + " " }
                        waitForMethod = drink.drink.items.contains { item in
                            let name = item.name.placeWords
                            return drink.drink.steps.contains { name.hasSuffix(" " + $0.placeWords) } ||
                                (drink.drink.items.count > 1 && !lines.contains { $0.contains(" " + name + " ") })
                        }
                    }
                } else if !rejected.cafes, spoken.recipes.isEmpty, SocialVenueTimeline.isTour(loaded.caption, track) {
                    // Give the reader a head start on long lists. Check a
                    // single batch, retaining only exact local matches for
                    // review while the complete video is still in flight.
                    let clues = Array(SocialVenueTimeline.candidates(loaded, track)
                        .filter { loaded.permitsCafe($0.name) }.prefix(3))
                    if clues.count > 1 {
                        let matches = try await stops(directory, clues, owner: owner, inbox: inbox, progress: progress)
                            .filter { $0.choices.count == 1 }
                        try check()
                        if matches.count > 1 { earlyStops = matches }
                    }
                } else if !rejected.cafes, spoken.isEmpty, checkCounter {
                    // For a venue with a coffee counter a tag may identify
                    // just the neighborhood. Reuse a single exact listing
                    // supported by both the author and the timed transcript.
                    let proposals = SocialVenueTimeline.candidates(loaded, track).filter {
                        $0.supportedByAuthor && $0.introduced && $0.mixedUse && loaded.permitsCafe($0.name)
                    }
                    if proposals.count == 1,
                       let match = try await stops(directory, proposals, owner: owner, inbox: inbox, progress: progress).first,
                       match.choices.count == 1 || match.differentDistrict != nil {
                        try check()
                        namedPreview = match
                        written.cafes = [match]
                    }
                }
                if !rejected.cafes, spoken.isEmpty, written.isEmpty, earlyStops.isEmpty,
                   let cafe = try await cityCafe(directory, loaded, evidence: track.blocks, progress: progress, check: check,
                                                 introductionOnly: true), cafe.taggedMatch != nil {
                    loaded.taggedCafe = cafe
                    written.includeTaggedCafe(cafe)
                }
            }
        }
        let post = loaded
        if post.secondaryRejections.hasTitles {
            // Timed subtitles can disprove a place from the provisional
            // caption. An empty preview must continue to the movie.
            post.secondaryRejections.apply(to: &written)
            written.cafes.removeAll { !post.permitsCafe($0.name) }
            earlyStops.removeAll { !post.permitsCafe($0.name) }
        }
        let useful = !written.isEmpty && written.recipes.allSatisfy { draft in
            draft.hasMeasuredParts || (draft.multipleFromPost == true && draft.canSave &&
                draft.drink.hasMethod && draft.drink.items.contains { $0.amount != nil })
        }
        if useful || !earlyStops.isEmpty, !finalOnly, post.movie != nil, !waitForMethod {
            if !earlyStops.isEmpty { written.cafes = earlyStops }
            written.awaitingMedia = true
            cached = Preview(owner: owner, link: link.identity, post: post, cues: timedCaption,
                             named: namedPreview, stops: earlyStops)
            let preview = Reading(findings: written, stage: .caption, rejected: rejections(post, evidence: timedCaption ?? []))
            guard !written.cafes.isEmpty else { return preview }
            let evidence = SocialPostEvidence(caption: post.caption, media: [], cues: timedCaption ?? [],
                                              description: post.accessibilityText,
                                              additionalDescription: post.additionalDescription)
            return locationChecked(preview, post: post, observations: evidence)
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
        var notices = SocialReader.Rejections()
        do {
            guard post.movie != nil else { throw RecipeImportError.unavailable }
            result = try await inspect(post, capture?.includeImages == true, progress)
            notices = result.notices
            guard result.framesDecoded > 0 else {
                speechOnly = result.evidence.filter { $0.kind == .speech }
                written.incomplete = written.incomplete || result.incomplete
                throw RecipeImportError.unreadable
            }
        } catch {
            try check()
            if SocialTicket.isReadCancellation(error) { throw error }
            let failure = attempt?.failedMedia(error, verified: post.credit) ?? error
            let coverText = await image
            let published = await track
            let other = SocialPostEvidence(caption: post.caption, media: speechOnly, cues: published,
                                           cover: coverText, description: post.accessibilityText,
                                           additionalDescription: post.additionalDescription,
                                           noticeContext: offeredDetails(post, forNotices: true),
                                           taggedBusiness: (post.taggedCafe ?? post.venueToCheck)?.name)
            try check()
            // A missing movie cannot make a dropped description or cue
            // trustworthy, even if no readable supplemental block remains.
            written.incomplete = written.incomplete || other.truncated || (post.cover != nil && coverText == nil) ||
                (post.subtitles != nil && published.isEmpty)
            capture?.media = other.blocks
            let rejected = rejections(post, evidence: other.blocks).including(other.notices).including(notices)
            // Another short link for the same post may have different
            // rows. Return the verdict even when this read lost no names.
            func fallback(_ findings: SocialFindings, stage: Reading.Stage = .details) -> Reading {
                locationChecked(Reading(findings: findings, stage: stage, rejected: rejected), post: post, observations: other)
            }
            let retryMedia = finalOnly && attempt?.media == .preview && attempt?.waitingForConnection != true &&
                SocialTicket.isConnectionFailure(error)
            // A title credit can refute a preview but is not, by itself,
            // a reason to finish a different visit after a network error.
            let contradicted = rejected.cafes || rejected.recipes || (rejected.hasTitles && (
                (written.cafes + earlyStops + (attempt?.findings.cafes ?? [])).contains { rejected.excludes($0.name) } ||
                (written.recipes + (attempt?.findings.recipes ?? [])).contains { rejected.excludesDrink($0.drink.name) }))
            let captionVisit = other.blocks.isEmpty && !contradicted && !other.truncated &&
                !post.missingDescription && !retryMedia && attempt?.checkingConfirmedRecipe != true &&
                !SocialCafeTag.explicitStores(in: post.caption).isEmpty
            if !other.blocks.isEmpty || contradicted || captionVisit {
                let eligible = post.checkingTitles(rejected)
                var partial = findings(eligible, source: source, evidence: other.blocks, allowStreetRefinement: !other.truncated)
                if other.audio.contains(where: { $0.channel == .dictation }) {
                    checkDictatedRecipes(in: &partial, source: source, eligible: eligible, extra: other.blocks,
                                         rejected: rejected, completeVideo: false)
                }
                partial = try await resolveVenues(directory, in: partial, post: post, written: written, observations: other,
                                                  rejected: rejected, preview: earlyStops, named: namedPreview,
                                                  owner: owner, inbox: inbox, progress: progress, check: check)
                try check()
                if contradicted {
                    partial.incomplete = true
                    return fallback(partial)
                }
                if captionVisit, partial.cafes.contains(where: { candidate in
                    // Each parse creates fresh IDs. A different identifier
                    // alone isn't evidence of a new or more specific stop.
                    !written.cafes.contains { prior in
                        prior.query.placeWords == candidate.query.placeWords &&
                        (prior.hasAddressToReview || !candidate.hasAddressToReview)
                    }
                }) {
                    // Don't let a cafe in a caption bypass the confirmed
                    // drink and interrupted connection retry guards below.
                    written.cafes = partial.cafes
                    written.incomplete = true
                    if written.recipes.isEmpty {
                        return fallback(written)
                    }
                } else if !captionVisit, !partial.isEmpty, !useful || !other.audio.isEmpty ||
                    Self.addsDetails(partial, to: written) {
                    partial.incomplete = true
                    return fallback(partial)
                }
            }
            if !earlyStops.isEmpty {
                written.cafes = earlyStops
                written.incomplete = true
                return fallback(written)
            }
            if useful {
                // Keep a caption that already requires explicit confirmation
                // actionable. A failed media read cannot clear an automatic
                // drink or a directory guess for unattended filing.
                if !written.cafes.isEmpty || written.recipes.contains(where: \.isCompleteForSocialSave) {
                    written.incomplete = true
                }
                return fallback(written, stage: .captionOnly)
            }
            // A failed film must not erase a separate shop or a written
            // ingredient list. Keep the first queued connection retry.
            guard !written.isEmpty, !other.truncated, attempt?.checkingConfirmedRecipe != true else { throw failure }
            if retryMedia { throw failure }
            rejected.apply(to: &written)
            Self.keepWrittenDetails(&written, caption: post.caption)
            try check()
            guard !written.isEmpty else { throw failure }
            return fallback(written)
        }
        // No offered image, a decoded image without text ("") and a
        // failed read (nil) have different implications for confirmation.
        let coverText = await image
        let published = await track
        let observations = SocialPostEvidence(caption: post.caption, media: result.evidence, cues: published,
                                              cover: coverText, description: post.accessibilityText,
                                              additionalDescription: post.additionalDescription,
                                              noticeContext: offeredDetails(post, forNotices: true),
                                              taggedBusiness: (post.taggedCafe ?? post.venueToCheck)?.name)
        try check()
        let extra = observations.blocks
        capture?.media = extra
        capture?.images = result.images
        var rejected = rejections(post, evidence: extra).including(observations.notices).including(notices)
        // A published timed track may contain a correction missing from
        // both the caption and local speech recognition. Only use a finished
        // reading to expand a serving. A partial one can still dispute it.
        let missedTrack = post.subtitles != nil && published.isEmpty
        let missedCover = post.cover != nil && coverText == nil
        let backup = observations.audio.contains(where: { $0.channel == .dictation })
        let partial = result.incomplete || observations.truncated || post.missingDescription || missedTrack || missedCover
        let eligible = post.checkingTitles(rejected)
        var findings = self.findings(eligible, source: source, evidence: extra,
                                     allowStreetRefinement: !observations.truncated,
                                     allowDirectionAdditions: useful && !partial && !backup, completeVideo: !partial)
        if findings.isEmpty && !observations.subtitles.isEmpty && !observations.audio.isEmpty {
            // A machine translation can obscure the original narration.
            let local = SocialPostEvidence(caption: post.caption, media: observations.frames + observations.audio, cues: [])
            findings = self.findings(eligible, source: source, evidence: local.blocks,
                                     allowStreetRefinement: !local.truncated && !observations.truncated)
            rejected.apply(to: &findings)
        }
        if backup {
            checkDictatedRecipes(in: &findings, source: source, eligible: eligible, extra: extra,
                                 rejected: rejected, completeVideo: !partial)
        }
        if !useful && (!findings.cafes.isEmpty || findings.recipes.contains(where: \.isCompleteForSocialSave)) {
            findings.incomplete = true
        }
        findings = try await resolveVenues(directory, in: findings, post: post, written: written, observations: observations,
                                            rejected: rejected, preview: earlyStops, named: namedPreview,
                                            owner: owner, inbox: inbox, progress: progress, check: check)
        // An ambiguous address remains blocked during discovery. When
        // the published sign explains it, keep only the original tag.
        // Never turn words from the disputed passage into a map query.
        if rejected.cafes, rejected.possibleAddressReference, !rejected.hasTitles, !observations.truncated,
           !senderRejections.cafes, !post.secondaryRejections.cafes, !notices.cafes,
           written.cafes.count == 1, let original = post.taggedCafe,
           written.cafes.first?.id == original.id,
           Self.showsBusinessAddress(original, in: observations) {
            var store = original
            store.selectedID = nil
            store.requiresLocationConfirmation = true
            findings.cafes = [store]
            findings.incomplete = true
            rejected.cafes = false
            rejected.possibleAddressReference = false
        }
        // A film with no audio track is silent. An unreadable track can
        // contain corrections even when the written recipe is complete.
        // Keep the visual result and explicit choices, but do not commit
        // an unattended write on the strength of a partial check.
        let unheard = result.speechUnavailable && observations.subtitles.isEmpty
        findings.incomplete = findings.incomplete || partial || backup ||
            (unheard && (!findings.cafes.isEmpty || findings.recipes.contains(where: \.isCompleteForSocialSave)))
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
        let stage: Reading.Stage = partial || backup ? .partial :
            unheard ? .frames : .video
        let reading = Reading(findings: findings, stage: stage, signs: signs, rejected: rejected)
        return locationChecked(reading, post: post, observations: observations)
    }

    private func checkDictatedRecipes(in findings: inout SocialFindings, source: String, eligible: SocialPublicPost,
                                       extra: [SocialEvidence], rejected: SocialReader.Rejections, completeVideo: Bool) {
        guard !findings.recipes.isEmpty else { return }
        // A backup transcript can turn a title card into ingredients
        // when it loses punctuation. Preserve independent written rows
        // and require a method and measured ingredients for new drafts.
        var original = self.findings(eligible, source: source,
                                     evidence: extra.filter { $0.channel != .spoken },
                                     allowStreetRefinement: false, completeVideo: completeVideo)
        SocialRecipeDrafts.checkReadings(in: &original, evidence: extra, caption: eligible.caption)
        rejected.apply(to: &original)
        if original.recipes.isEmpty {
            findings.recipes.removeAll { draft in
                !completeVideo || !draft.hasMeasuredParts || !SocialReader.supportsAutomaticSave(draft) ||
                    ([draft.drink] + draft.selected).contains { part in
                        part.items.contains { !SocialRecipeDrafts.isIngredientLabel($0.name) }
                    }
            }
        } else {
            findings.recipes = original.recipes
        }
        // A clean caption may already have a checkmark. A second voice
        // model cannot silently keep that selection after a partial read.
        for index in findings.recipes.indices where findings.recipes[index].warnings.isEmpty {
            findings.recipes[index].warn("Check the amounts and steps against the original post.")
        }
        findings.captionRecipe = nil
        findings.draftSource = nil
        findings.earlierCardItems = nil
        findings.incomplete = true
    }

    /// A speaker can point to a shop's published contact card.
    /// Require the name, numbered street and town together in a real
    /// frame near the speaker's reference. A cover alone cannot qualify.
    private static func showsBusinessAddress(_ cafe: SocialCafe, in reading: SocialPostEvidence) -> Bool {
        guard let tag = cafe.tag, tag.cityOnly != true, !tag.street.isEmpty, !cafe.city.isEmpty,
              SocialCafeTag.hasCoffeeContext(cafe.name),
              SocialEvidence.withinNoticeLimit("", reading.frames + reading.subtitles + reading.audio) else { return false }
        let street = SocialCafeTag.streetKey(tag.street)
        guard street.first?.isNumber == true, street.contains(" ") else { return false }
        let city = " " + cafe.city.placeWords + " "
        let shop = cafe.name.placeWords
        let shorter = shop.replacingOccurrences(of: #" (?:coffee shop|cafe|coffee)$"#, with: "", options: .regularExpression)
        let reference = (reading.audio + reading.subtitles).filter { $0.text.recipeContains(#"\btheir\h+address\b"#) }
        guard (1...12).contains(reference.count) else { return false }
        var shown = [Int]()
        for frame in reading.frames where frame.text.utf8.count <= 8192 && frame.text.contains(where: \.isNumber) {
            let words = " " + frame.text.placeWords + " "
            // A separate "coffee" line can describe the menu of an
            // unrelated business with a similar name. A shortened name
            // must contain its own coffee clue or occupy the whole line.
            let shortLabel = shorter != shop && shorter.contains(" ") &&
                ((SocialCafeTag.hasCoffeeContext(shorter) && words.contains(" " + shorter + " ")) ||
                 (SocialCafeTag.hasCoffeeContext(words) &&
                  frame.text.split(whereSeparator: \.isNewline).contains { String($0).placeWords == shorter }))
            guard words.contains(" " + shop + " ") || shortLabel
            else { continue }
            for line in frame.text.split(whereSeparator: \.isNewline) {
                let field = " " + String(line).placeWords + " "
                guard let boundary = field.range(of: city, options: .backwards),
                      let start = field[..<boundary.lowerBound].firstIndex(where: \.isNumber) else { continue }
                // Match the whole town. A street in a longer locality
                // that starts with the same words is not corroboration.
                let suffix = String(field[boundary.upperBound...]).recipeTrim
                guard tag.acceptsTownSuffix(suffix, in: String(line), city: cafe.city) else { return false }
                let sign = SocialCafeTag.streetKey(String(field[start..<boundary.lowerBound]))
                guard street == sign || (sign.contains(" ") && street.hasPrefix(sign + " ") &&
                      ["street", "lane", "road", "avenue", "drive", "place", "boulevard", "way"].contains(
                          String(street.dropFirst(sign.count + 1)))) else { return false }
                shown.append(frame.position)
            }
        }
        return reference.allSatisfy { clue in shown.contains { abs($0 - clue.position) <= 5 } }
    }

    /// Preserve the named shop while leaving a contradictory address
    /// to the person's own search. Never let a broad retry undo that.
    private func locationChecked(_ reading: Reading, post: SocialPublicPost,
                                 observations: SocialPostEvidence) -> Reading {
        var found = reading.findings
        guard !reading.rejected.cafes,
              var shop = SocialVenueTimeline.disputedBranch(post, observations: observations, found: found,
                                                            supporting: offeredDetails(post)) ??
                SocialVenueTimeline.disputedCity(post, observations: observations, found: found,
                                                 supporting: offeredDetails(post)) ??
                SocialVenueTimeline.disputedRegion(post, observations: observations, found: found,
                                                   supporting: offeredDetails(post)),
              !reading.rejected.excludes(shop.name) else { return reading }
        shop.withholdLocation()
        found.cafes = [shop]
        var rejected = reading.rejected
        rejected.conflictingLocation = true
        return Reading(findings: found, stage: reading.stage, signs: reading.signs, rejected: rejected)
    }

    /// Rows get fresh IDs on a second parse. Compare compatible business
    /// details and a strictly extended method, never the new identifiers.
    private static func addsDetails(_ next: SocialFindings, to prior: SocialFindings) -> Bool {
        if next.cafes.count > prior.cafes.count || next.recipes.count > prior.recipes.count ||
            next.recipes.map(\.warnings) != prior.recipes.map(\.warnings) { return true }
        if next.cafes.count == prior.cafes.count,
           next.cafes.contains(where: { place in prior.cafes.contains(where: place.refines) }) { return true }
        return zip(prior.recipes, next.recipes).contains { before, after in
            before.creator == after.creator && before.source == after.source &&
                after.drink.steps.count == before.drink.steps.count + 1 && before.matchesVideo(after)
        }
    }

    /// Without the movie, require a named card with two distinct measured
    /// ingredients printed directly in the caption. One serving size, a
    /// menu or an unattached thumbnail is not a recipe.
    private static func keepWrittenDetails(_ result: inout SocialFindings, caption: String) {
        let words = " " + caption.placeWords + " "
        let lines = caption.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
        result.cafes.removeAll { place in
            place.tag == nil && (place.city.isEmpty || SocialCafeTag.businessLabel(place.name) == nil ||
                !words.contains(" " + place.name.placeWords + " "))
        }
        for index in result.cafes.indices {
            result.cafes[index].requiresLocationConfirmation = true
            result.cafes[index].selectedID = nil
        }
        let pins = result.cafes.map { $0.name.placeWords }
        let card = lines.filter { line in
            guard line.hasPrefix("📍") else { return !line.isEmpty }
            let label = line.placeWords + " "
            return !pins.contains { label.hasPrefix($0 + " ") }
        }
        result.recipes.removeAll { draft in
            if draft.hasMeasuredParts { return false }
            let items = draft.drink.items
            guard let heading = card.first, draft.components.isEmpty, !draft.drink.hasMethod,
                  SocialReader.supportsAutomaticSave(draft),
                  Set(items.map { $0.name.ingredientKey }).count >= 2,
                  (SocialRecipeDrafts.explicitTitle(heading) ?? heading.socialTitleText).ingredientKey ==
                    draft.drink.name.ingredientKey
            else { return true }
            var rows = card.dropFirst()
            if rows.first?.recipeContains(#"^ingredients?\h*:?$"#) == true { rows = rows.dropFirst() }
            return rows.count != items.count || !zip(rows, items).allSatisfy { row, item in
                let text = row.replacingOccurrences(of: #"^[-•*]\h+"#, with: "", options: .regularExpression)
                guard let portion = SocialRecipeDrafts.listedAmount(text), portion.amount != nil, !portion.unit.isEmpty,
                      SocialRecipeDrafts.isIngredientLabel(portion.name) else { return false }
                return portion.name == item.name && portion.unit == item.unit && portion.amount == item.amount
            }
        }
        result.captionRecipe = nil
        result.draftSource = nil
        result.incomplete = true
    }

    /// A drink can share a post with a separate visit. Require the visit
    /// itself, not a brand on a bottle, a repeated logo or an ingredient.
    /// Only a town supplied by the post or a locally paired scene qualifies.
    private static func visitBesideDrink(_ post: SocialPublicPost, _ evidence: SocialPostEvidence,
                                         recipes: [RecipeImport]) -> SocialVenueTimeline.Candidate? {
        guard !evidence.truncated, !post.missingDescription, post.album == nil, post.taggedCafe == nil else { return nil }
        let blocks = [post.caption] + evidence.blocks.map(\.text)
        let script = blocks.joined(separator: "\n")
        guard script.recipeContains(#"\b(?:at|visit(?:ed|ing)?|stopped by|went to|headed to|checked out)\b"#),
              !script.recipeContains(#"https?://|\b(?:ad|ads|contact|paid|sponsorship|shop online|use (?:my |the )?(?:code|coupon)|promo|discount|changed (?:our|my) minds?|another (?:cafe|shop))\b"#),
              !SocialVenueTimeline.promotional(script), !SocialVenueTimeline.merchandise(script),
              !SocialCafeTag.rejectsVisit(script) else { return nil }
        var visits = Set<String>(), stores = Set<String>(), towns = Set<String>()
        for text in blocks where !text.isEmpty {
            guard !Task.isCancelled, SocialVenueTimeline.publicAddressContext(text) else { return nil }
            for row in text.split(whereSeparator: \.isNewline) {
                let line = String(row).recipeTrim
                if let location = line.recipeGroups(#"^(?:📍|📌|city\h*:|location\h*:|(?:we are|we['’]re|i am|i['’]m) (?:here |now )?in )\h*(.{2,60}?)[.!]?$"#).first,
                   let town = SocialCafeTag.printedTown(location) { towns.insert(town.townKey) }
                if line.localizedCaseInsensitiveContains(" in "), let town = SocialVenueTimeline.visitTown(line) {
                    towns.insert(town.townKey)
                }
                for title in SocialCafeTag.storefronts(in: line) {
                    let suffix = " " + title.name.placeWords
                    stores.insert(title.name.placeWords)
                    let phrase = line.placeWords
                    guard title.introduced, !line.recipeContains(#"[@＠#＃_]"#), phrase.hasSuffix(suffix) else { continue }
                    let lead = String(phrase.dropLast(suffix.count))
                    if lead.recipeContains(#"^(?:(?:today|then|finally|now|next) )?(?:(?:i|we) (?:am |are |just |finally )?)?(?:at|visit(?:ed|ing)?|went to|stopped (?:at|by)|headed to|checked out)$"#) {
                        visits.insert(title.name.placeWords)
                    }
                }
            }
        }
        guard towns.count <= 1, visits.count == 1, visits == stores, let key = visits.first else { return nil }
        for recipe in recipes {
            for part in [recipe.drink] + recipe.components {
                let labels = [part.name] + part.items.map(\.name)
                if labels.contains(where: { (" " + $0.placeWords + " ").contains(" " + key + " ") }) { return nil }
            }
        }
        let candidates = SocialVenueTimeline.candidates(post, evidence)
        guard candidates.count <= 1 else { return nil }
        var candidate: SocialVenueTimeline.Candidate
        if let clue = candidates.first {
            candidate = clue
        } else {
            guard let city = post.taggedCity, let clue = SocialCafeTag.locationClue(city, caption: post.caption,
                                                                                    evidence: evidence.blocks) else { return nil }
            candidate = .init(name: clue.name, city: city, second: 0, supportedByAuthor: false, supportedBySign: false,
                              introduced: true, district: clue.area, street: clue.tag?.street ?? "")
        }
        guard candidate.name.placeWords == key, post.permitsCafe(candidate.name), !candidate.mixedUse,
              !candidate.city.isEmpty, towns.isEmpty || towns == [candidate.city.townKey],
              post.taggedCity == nil || post.taggedCity?.townKey == candidate.city.townKey else { return nil }
        candidate.exactListingOnly = true
        candidate.canSearchCategory = false
        candidate.reviewIfMissing = false
        return candidate
    }

    /// The same venue rules apply to a full movie and a verified transcript
    /// whose movie could not be opened. Frame labels are added only by the
    /// caller that decoded real frames.
    private func resolveVenues(_ directory: Directory, in parsed: SocialFindings, post: SocialPublicPost, written: SocialFindings,
                               observations: SocialPostEvidence, rejected: SocialReader.Rejections,
                               allowStreetRefinement: Bool = true,
                               preview earlyStops: [SocialCafe], named namedPreview: SocialCafe?,
                               owner: String, inbox: RecipeInbox, progress: Progress?,
                               check: () throws -> Void) async throws -> SocialFindings {
        let post = post.checkingTitles(rejected)
        var written = written
        written.cafes.removeAll { !post.permitsCafe($0.name) }
        let namedPreview = namedPreview.flatMap { post.permitsCafe($0.name) ? $0 : nil }
        let earlyStops = earlyStops.filter { post.permitsCafe($0.name) }
        var findings = parsed
        // A veto in an observation removed from the positive reading
        // must cover both a late fallback and the original preview.
        rejected.apply(to: &findings)
        let extra = observations.blocks
        let tour = SocialVenueTimeline.isTour(post.caption, observations)
        // A complete spoken visit may already be in the line reader.
        // Carry a completed lookup back to that row even if every
        // directory result was in another region.
        let regionalVisit = !observations.truncated && findings.cafes.count == 1 &&
            findings.cafes.first?.tag?.regionCode != nil && findings.cafes.first?.awaitsLookup == true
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
                  let named = try await cityCafe(directory, post, evidence: offeredDetails(post) + extra,
                                                 progress: progress, check: check, introductionOnly: true,
                                                 retainVisit: regionalVisit) {
            findings.cafes = [named]
        } else if !tour, !findings.recipes.isEmpty, findings.cafes.isEmpty, written.cafes.isEmpty,
                  let visit = Self.visitBesideDrink(post, observations, recipes: findings.recipes) {
            let shops = try await stops(directory, [visit], owner: owner, inbox: inbox, progress: progress)
            try check()
            if let shop = shops.first, shop.choices.count == 1, let place = shop.choices.first,
               place.locality?.townKey == visit.city.townKey ||
                (place.locality == nil && place.district?.townKey != visit.city.townKey && place.hasLocality(visit.city)) {
                findings.cafes = [shop]
            }
        } else if (findings.recipes.isEmpty || tour) && (written.cafes.isEmpty || tour) {
            let candidates = SocialVenueTimeline.candidates(post, observations).filter { clue in
                post.permitsCafe(clue.name) && !written.cafes.contains { $0.name.placeWords == clue.name.placeWords }
            }
            let supported = try await stops(directory, candidates, owner: owner, inbox: inbox, progress: progress,
                                            preview: earlyStops)
            try check()
            if !supported.isEmpty {
                let merged = SocialVenueTimeline.mergingPins(findings.cafes, from: extra, written: written.cafes,
                                                             supported: supported, candidates: candidates)
                findings.cafes = Array(merged.prefix(24))
                findings.incomplete = findings.incomplete || supported.count != candidates.count || merged.count > 24
            } else if findings.isEmpty,
                      let shop = try await cityCafe(directory, post, evidence: extra, progress: progress, check: check,
                                                    retainVisit: !tour && !observations.truncated, frames: observations.frames) {
                findings.includeTaggedCafe(shop)
                if shop.awaitsLookup { findings.incomplete = true }
            }
        }
        if !rejected.cafes, !observations.truncated, namedPreview == nil, post.taggedCafe == nil {
            // The recipe reader can join two sentence fragments. A
            // tour can instead speak a list of complete names.
            // Preserve their order in the original track.
            let segments = observations.audio + observations.subtitles
            let clues = (segments.isEmpty ? extra : extra.filter { $0.kind != .speech } + segments)
                .sorted { $0.position < $1.position }
            let (mentioned, omitted) = SocialVenueTimeline.statedStores(post, evidence: offeredDetails(post) + clues,
                                                                        found: findings, tour: tour,
                                                                        allowGuide: offeredDetails(post).isEmpty)
            if omitted { findings.incomplete = true }
            if !mentioned.isEmpty {
                let needed = mentioned.filter { item in
                    !item.city.isEmpty && !findings.cafes.contains { place in
                        item.name.placeWords == place.name.placeWords && (!place.area.isEmpty ||
                            place.tag != nil || place.chosen != nil || place.differentDistrict != nil)
                    }
                }
                let located = try await stops(directory, needed, owner: owner, inbox: inbox,
                                              progress: progress, preview: earlyStops)
                if await directory.omittedSupplement { findings.incomplete = true }
                try check()
                for (offset, item) in mentioned.enumerated() {
                    let match: SocialCafe
                    if item.city.isEmpty {
                        match = item.clue
                    } else {
                        guard let place = located.first(where: { $0.name.placeWords == item.name.placeWords &&
                            $0.city.townKey == item.city.townKey }), !place.choices.isEmpty else { continue }
                        match = place
                    }
                    if let index = findings.cafes.firstIndex(where: {
                        $0.name.placeWords == match.name.placeWords &&
                        ($0.city.isEmpty || $0.city.townKey == match.city.townKey)
                    }) {
                        let old = findings.cafes[index]
                        guard old.tag == nil, old.area.isEmpty, old.chosen == nil, old.differentDistrict == nil else { continue }
                        var updated = match
                        updated.tip = old.tip
                        findings.cafes[index] = updated
                    } else if findings.cafes.count < 24 {
                        // A later stop may have arrived in the fast pass.
                        // Fit this one in its original place, without
                        // disturbing the order of the existing stops.
                        let following = mentioned.dropFirst(offset + 1)
                        let next = findings.cafes.firstIndex { shop in
                            following.contains { $0.name.placeWords == shop.name.placeWords &&
                                $0.city.townKey == shop.city.townKey }
                        } ?? findings.cafes.endIndex
                        findings.cafes.insert(match, at: next)
                    } else { findings.incomplete = true }
                }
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
            SocialVenueTimeline.refine(&findings, post: post, evidence: extra,
                                       allowStreetRefinement: allowStreetRefinement && !observations.truncated && host?.incomplete != true)
        }
        findings.cafes.removeAll { !post.permitsCafe($0.name) }
        return findings
    }

    /// Check a bounded number of extracted names in parallel. Each result
    /// stays associated with its original timestamp even if requests finish
    /// out of order. No neighboring dialogue, link or handle leaves the device.
    private func stops(_ directory: Directory, _ clues: [SocialVenueTimeline.Candidate], owner: String, inbox: RecipeInbox,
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
                        var places: [SocialMapPlace]?
                        if !item.city.isEmpty, let terms = item.clue.directoryQuery {
                            places = try await directory.lookup(terms, mixedUse: item.mixedUse,
                                                                 supplement: item.requiresCity, using: search)
                        }
                        try Task.checkCancellation()
                        guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                        var match = item.checked(places)
                        // Only retry a completed search with no usable listings.
                        // Competing local names can each be plausible in isolation.
                        if item.canSearchCategory, let places, match?.hasAddressToReview != true,
                           !places.contains(where: { item.checked([$0])?.hasAddressToReview == true }) {
                            var expanded = item.clue
                            expanded.name += " Coffee"
                            if let terms = expanded.directoryQuery {
                                try Task.checkCancellation()
                                guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                                let more = try await directory.lookup(terms, mixedUse: item.mixedUse, using: search)
                                try Task.checkCancellation()
                                guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
                                if let alternative = item.checked(more),
                                   alternative.hasAddressToReview || (more == nil && match != nil) {
                                    match = alternative
                                }
                            }
                        }
                        return (index, match)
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
    private func cityCafe(_ directory: Directory, _ post: SocialPublicPost, evidence: [SocialEvidence],
                          progress: Progress?, check: () throws -> Void, introductionOnly: Bool = false,
                          retainVisit: Bool = false, frames: [SocialEvidence] = []) async throws -> SocialCafe? {
        guard post.taggedCafe == nil, !rejections(post, evidence: evidence).cafes else { return nil }
        let spoken: SocialCafe? = {
            guard retainVisit, !introductionOnly, post.taggedCity == nil, post.caption.isEmpty,
                  host?.incomplete != true, offeredDetails(post).isEmpty, evidence.count == 1,
                  let line = evidence.first, line.kind == .speech, line.channel != nil else { return nil }
            return SocialCafeTag.spokenVisit(line.text, post: post)
        }()
        guard var shop = SocialCafeTag.locationClue(post.taggedCity, caption: post.caption,
                                                    evidence: evidence, introductionOnly: introductionOnly) ?? spoken,
              post.permitsCafe(shop.name), let terms = shop.directoryQuery
        else { return nil }
        await progress?(.location)
        try check()
        let matches = try await directory.lookup(terms, using: searchVenue)
        try check()
        shop.resolve(matches ?? [])
        if !shop.choices.isEmpty { return shop }
        // Keep a visit on its own evidence, never on the strength of a
        // rejected listing. A namesake in another region is no different
        // from an empty directory. Do not surface its address.
        guard retainVisit, shop.area.isEmpty, let tag = shop.tag, tag.street.isEmpty,
              host?.incomplete != true, !post.caption.contains("@"), !post.caption.contains("＠"),
              SocialCafeTag.isShopName(shop.name), SocialCafeTag.displayName(shop.name) else { return nil }
        let reports = offeredDetails(post) + evidence
        let key = shop.name.placeWords
        if let matches, !matches.isEmpty {
            guard tag.regionCode != nil, tag.validRegion, matches.allSatisfy({ place in
                guard place.valid, place.coffeeCategory, place.name.placeWords == key,
                      let locality = place.locality, !locality.isEmpty else { return false }
                if locality.townKey != shop.city.townKey {
                    // The town in the visit is only a neighborhood of
                    // this other city. Never adopt that neighborhood.
                    return place.district?.townKey == shop.city.townKey
                }
                return !tag.permitsRegion(of: place.address, city: shop.city, forReview: true)
            }) else { return nil }
        }
        let blocks = [post.caption] + reports.map(\.text)
        for report in blocks {
            guard !Task.isCancelled, !SocialCafeTag.rejectsVisit(report),
                  !report.recipeContains(#"\b(?:another|a different) (?:cafe|coffee shop|place) instead\b"#),
                  !SocialVenueTimeline.promotional(report), !SocialVenueTimeline.merchandise(report),
                  SocialCafeTag.storefronts(in: report).allSatisfy({ $0.name.placeWords == key }) else { return nil }
            // A second place card for the same shop could name another branch.
            if report.contains(where: \.isNewline), report.split(whereSeparator: \.isNewline).contains(where: {
                (" " + String($0).placeWords).hasSuffix(" " + key)
            }) { return nil }
        }
        if tag.regionCode == nil, spoken?.query == shop.query {
            shop.requiresLocationConfirmation = true
            shop.directoryChecked = matches != nil
            return shop
        }
        var statements = tag.regionCode == nil ? [post.caption] : blocks
        if tag.regionCode == nil, let line = SocialVenueTimeline.isolatedVisit(to: shop, context: blocks,
                                                                             evidence: evidence, frames: frames) {
            statements.append(line)
        }
        guard let visit = statements.first(where: { line in
            let words = line.placeWords
            guard let title = words.range(of: key + " in " + shop.city.placeWords),
                  String(words[..<title.lowerBound]).recipeTrim.recipeContains(
                    #"\b(?:at|visited|stopped by|went to|headed to|walked to)$"#),
                  let named = SocialCafeTag.locationClue(nil, caption: line, evidence: [], introductionOnly: true)
            else { return false }
            return named.query == shop.query && named.tag?.regionCode == tag.regionCode
        }), SocialVenueTimeline.sharedTown(visit == post.caption ? visit : post.caption + "\n" + visit,
                                           evidence: reports)?.townKey == shop.city.townKey else { return nil }
        shop.requiresLocationConfirmation = true
        shop.directoryChecked = matches != nil
        return shop
    }

    /// Read consecutive pairs to overlap transfers, then run Vision on one
    /// image at a time. Neither photo bytes nor slide text enter the inbox.
    private func readPhotos(_ directory: Directory, _ album: SocialPublicPost.Album, post: SocialPublicPost, source: String,
                            owner: String, inbox: RecipeInbox, capture: Capture?, progress: Progress?,
                            check: () throws -> Void) async throws -> Reading {
        let timer = SocialReadInterval(.album)
        defer { timer.finish() }
        let pages = album.pages
        var samples = SocialMovieReader.ImageSamples()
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
        var notices = SocialReader.Rejections()
        var checked = 0
        var covered = Set<Int>()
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
                    let text = try autoreleasepool {
                        try SocialPostHTTP.slideText(data) { image, text in
                            if index == 0 || index == pages.count - 1 {
                                SocialPosterSamples.active?.offer(image, at: .slide(index))
                            }
                            if capture?.includeImages == true {
                                samples.consider(image, text: text, position: index + 1,
                                                 progress: Double(index) / Double(pages.count))
                            }
                        }
                    }
                    guard text.utf8.count <= 3200 else {
                        notices = notices.including(SocialReader.rejections("", [
                            .init(kind: .slide, position: index + 1, text: text)
                        ], fragment: true))
                        throw RecipeImportError.tooLarge
                    }
                    checked += 1
                    covered.insert(index)
                    if !text.isEmpty { evidence.append(.init(kind: .slide, position: index + 1, text: text)) }
                } catch {
                    try check()
                    if SocialTicket.isReadCancellation(error) { throw error }
                    failure = error
                }
                if offset == 0 { await progress?(.photos(done: index + 1, total: pages.count)) }
            }
        }
        try check()
        // Fill a gap at the slide's original position. Descriptions that
        // accompany readable pictures are separate clues, never extra pages.
        var descriptions = [SocialEvidence]()
        var fromDescription = Set<Int>()
        for index in pages.indices {
            guard let text = album.altText(at: index) else { continue }
            let page = index + 1
            covered.insert(index)
            if let observed = evidence.first(where: { $0.position == page }) {
                if observed.text != text {
                    descriptions.append(.init(kind: .frame, position: page, text: text, isSupportingDetail: true))
                }
            } else {
                fromDescription.insert(page)
                evidence.append(.init(kind: .slide, position: page, text: text))
            }
        }
        let filledGap = !fromDescription.isEmpty
        if filledGap { evidence.sort { $0.position < $1.position } }
        let details = evidence + descriptions
        capture?.media = details.map { fromDescription.contains($0.position) ? $0.supportingDetail : $0 }
        capture?.images = samples.images
        let rejected = rejections(post, evidence: details).including(notices)
        // An address can distinguish two branches only if every page
        // had a chance to supply a conflicting location. A verified
        // description can stand in for an unavailable image.
        let completePages = !album.truncated && !post.missingDescription && covered.count == pages.count
        let completePictures = completePages && !filledGap && checked == pages.count && descriptions.isEmpty
        var found = findings(post, source: source, evidence: evidence, supporting: descriptions,
                             allowStreetRefinement: completePages, allowDirectionAdditions: completePictures)
        rejected.apply(to: &found)
        var observations: SocialPostEvidence?
        if !rejected.cafes && (!details.isEmpty || !SocialCafeTag.explicitStores(in: post.caption).isEmpty) {
            // A photo sequence may be a tour or have both a drink and a
            // shop. Preserve card boundaries. A page number is never shown
            // as a time or represented as a decoded video frame.
            let cards = details.map { SocialEvidence(kind: .frame, position: $0.position, text: $0.text) }
            let albumEvidence = SocialPostEvidence(caption: post.caption, media: cards, cues: [])
            observations = albumEvidence
            let written = findings(post, source: source, evidence: [])
            found = try await resolveVenues(directory, in: found, post: post, written: written, observations: albumEvidence,
                                            rejected: rejected, allowStreetRefinement: completePages, preview: [], named: nil,
                                            owner: owner, inbox: inbox,
                                            progress: progress, check: check)
            try check()
            found.incomplete = found.incomplete || albumEvidence.truncated
        }
        func reading(_ stage: Reading.Stage) -> Reading {
            let page = Reading(findings: found, stage: stage, rejected: rejected)
            guard let observations else { return page }
            return locationChecked(page, post: post, observations: observations)
        }
        guard checked > 0 else {
            guard !found.isEmpty else { throw failure ?? RecipeImportError.unavailable }
            found.incomplete = true
            return reading(filledGap ? .details : .captionOnly)
        }
        let partial = album.truncated || post.missingDescription || checked != pages.count || filledGap
        found.incomplete = found.incomplete || partial
        return reading(partial ? .partial : .photos)
    }

    private func offeredDetails(_ post: SocialPublicPost, forNotices: Bool = false) -> [SocialEvidence] {
        var details = (forNotices ? host?.evidence : host?.placeEvidence) ?? []
        let offered = host?.caption.recipeTrim ?? ""
        if !offered.isEmpty && !post.caption.contains(offered) && offered.utf8.count <= 8192 {
            details.insert(.init(kind: .frame, position: 0, text: offered), at: 0)
        }
        return details.map(\.supportingDetail)
    }

    private func rejections(_ post: SocialPublicPost, evidence: [SocialEvidence]) -> SocialReader.Rejections {
        // Verified descriptions can rule out a lookup before the first
        // preview. Read them independently of the media block budget, but
        // never promote a description to a caption or a decoded frame.
        let hostDetails = offeredDetails(post, forNotices: true)
        var page = [SocialEvidence]()
        for text in [post.accessibilityText, post.additionalDescription].compactMap({ $0 }) {
            page.append(.init(kind: .frame, position: 0, text: text))
        }
        if let album = post.album {
            for index in album.pages.indices {
                if let text = album.altText(at: index) {
                    page.append(.init(kind: .slide, position: index + 1, text: text))
                }
            }
        }
        let all = SocialReader.rejections(post.caption, page.map(\.supportingDetail) + hostDetails + evidence,
                                          taggedBusiness: (post.taggedCafe ?? post.venueToCheck)?.name)
        return all.including(post.secondaryRejections).including(senderRejections).including(.init(cafes: post.missingDescription))
    }

    // Comparing on a copy retains disagreements without replacing a
    // complete list, an existing link, or an already displayed method.
    private static func disagreements(_ a: RecipePart, _ b: RecipePart) -> [String] {
        var copy = RecipeImport(drink: a)
        SocialRecipeDrafts.compareCard(b, to: &copy)
        return copy.warnings
    }

    private static func albumTitle(_ name: String) -> String {
        name.placeWords.replacingOccurrences(of: #"^(?:our|my|the) "#, with: "", options: .regularExpression)
    }

    private static let albumTitleWarning = "Check the recipe name against the photo."

    // Either side of a page can explicitly label its drink without
    // giving the measures. Only compare it to titles on that same page.
    private static func checkAlbumLabels(in result: inout SocialFindings, slides: [SocialEvidence],
                                         descriptions: [SocialEvidence]) {
        guard !result.recipes.isEmpty, !slides.isEmpty, !descriptions.isEmpty else { return }
        for (labels, pages) in [(slides, descriptions), (descriptions, slides)] {
            for block in labels where block.text.count <= 88 && !block.text.contains(where: \.isNewline) {
                guard let label = SocialRecipeDrafts.explicitTitle(block.text),
                      let page = pages.first(where: { $0.position == block.position }) else { continue }
                let titles = Set(page.text.split(whereSeparator: \.isNewline).prefix(100).filter { $0.count <= 80 }
                    .map { line in
                        let text = String(line).recipeTrim
                        return albumTitle(SocialRecipeDrafts.explicitTitle(text) ?? text.socialTitleText)
                    })
                guard !titles.contains(albumTitle(label)) else { continue }
                for index in result.recipes.indices where titles.contains(albumTitle(result.recipes[index].drink.name)) {
                    result.recipes[index].warn(albumTitleWarning)
                }
            }
        }
    }

    // A continuous tutorial can supply one instruction per description.
    // Require matching step numbers, or two sections where the second
    // explicitly refers to a measured ingredient from the first.
    private static func continuedRecipe(source: String, caption: String, slides: [SocialEvidence],
                                        descriptions: [SocialEvidence]) -> SocialFindings? {
        guard (3...10).contains(slides.count), let cover = slides.first, cover.position == 1,
              !caption.contains(where: \.isNumber), !cover.text.contains(where: \.isNewline) else { return nil }
        func heading(_ line: String) -> Bool {
            let title = line.socialTitleText
            return title.count <= 72 && (title.recipeContains(#"\b"# + SocialRecipeDrafts.preparation + "$") ||
                title.recipeContains(SocialRecipeDrafts.drinkHeading))
        }
        // A photo description may identify the title with a short label.
        // A second named recipe on the cover invalidates the sequence.
        let intro = (descriptions.first(where: { $0.position == 1 })?.text ?? "")
            .replacingOccurrences(of: #"(?i)^(?:(?:handwritten|printed|photo|cover|recipe)\h+){0,2}title[:,–—-]\h*"#,
                                  with: "", options: .regularExpression)
        let title = heading(cover.text) ? cover.text : intro
        let key = albumTitle(title)
        guard heading(title), !title.contains(where: \.isNewline),
              (!heading(intro) || albumTitle(intro) == key) else { return nil }
        if heading(caption), albumTitle(caption) != key {
            guard albumTitle(intro) == key, caption.split(whereSeparator: \.isWhitespace).count > 7,
                  !caption.recipeContains(#"(?m)^(?:recipe|drink)\b"#), !SocialRecipeDrafts.isInstruction(caption)
            else { return nil }
        }
        var sequence = [SocialEvidence(kind: .slide, position: 1, text: title)]
        let numbered = slides.enumerated().dropFirst().allSatisfy { index, page in
            SocialRecipeDrafts.labelsStep(page.text, index: index, total: slides.count - 1)
        }
        // One concluding photograph can show the result. A correction,
        // instruction or extra recipe must never be silently discarded.
        var pages = slides
        if !numbered, slides.count == 4, let closing = slides.last, closing.position == 4,
           !heading(closing.text), let note = descriptions.first(where: { $0.position == closing.position }),
           note.text.recipeContains(#"^(?:a|an|the)\h+(?:\p{L}+\h+){0,3}(?:glass|cup|mug|drink|beverage|photo|image|picture)\b"#) {
            let harmless = [closing.text, note.text].allSatisfy { text in
                text.count <= 120 && !text.contains(where: \.isNewline) && !text.contains(where: \.isNumber) &&
                    !text.recipeContains(#"\b(?:correction|wrong|mistake|instead|update|optional|step|part|recipe|use|skip|omit|leave out|without|no|not|never|don['’]t|remove|only|add|more|less|extra|change|replace|swap)\b"#) &&
                    !SocialRecipeDrafts.isInstruction(text) && !SocialRecipeDrafts.beginsMeasurement(text)
            }
            if harmless { pages.removeLast() }
        }
        guard numbered || (pages.count == 3 && pages.dropFirst().allSatisfy({
            $0.text.count <= 40 && !$0.text.contains(where: \.isNewline) &&
                !$0.text.contains(where: \.isNumber) && !heading($0.text)
        })) else { return nil }
        for (index, page) in pages.enumerated().dropFirst() {
            guard page.position == index + 1,
                  let text = descriptions.first(where: { $0.position == page.position })?.text.recipeTrim else { return nil }
            // Consume a single label separator. A period immediately
            // before a digit belongs to the dose, even after a colon.
            let prefix = #"^(?:step|part)\h+0?"# + String(index) + #"\b(?![.,]\d)\s*(?:[:)]|[.\-–—](?!\d))?\s*"#
            let body = text.replacingOccurrences(of: prefix, with: "", options: [.regularExpression, .caseInsensitive])
            guard !body.isEmpty, !body.recipeContains(#"^(?:step\b|part\b|[−+\-–—])"#),
                  body.split(whereSeparator: \.isNewline).allSatisfy({
                let line = String($0).recipeTrim
                return SocialRecipeDrafts.isInstruction(line) || SocialRecipeDrafts.beginsMeasurement(line)
            }) else { return nil }
            sequence.append(.init(kind: .slide, position: page.position, text: body))
        }
        var read = SocialReader.read(source: source, caption: "", supplemental: sequence)
        guard read.cafes.isEmpty, read.recipes.count == 1, let recipe = read.recipes.first,
              albumTitle(recipe.drink.name) == albumTitle(title) else { return nil }
        if !numbered {
            let first = " " + sequence[1].text.placeWords + " "
            let label = " " + slides[1].text.placeWords + " "
            let final = " " + sequence[2].text.placeWords + " "
            let references = recipe.drink.items.filter { $0.amount != nil }.flatMap { item -> [String] in
                let name = item.name.placeWords
                guard !name.isEmpty, first.contains(" " + name + " ") else { return [] }
                var names = label.contains(" " + name + " ") ? [name] : []
                // A shorter reference needs the same modifier in the
                // cover, the section label, its measured ingredient
                // and the explicit instruction using that preparation.
                if let head = name.split(separator: " ").first, head.count >= 3, head != name,
                   (" " + key + " ").contains(" " + head + " "), label.contains(" " + head + " ") {
                    names += [" mixture", " layer", " blend"].map { String(head) + $0 }
                }
                return names.flatMap { term in
                    ["that ", "this ", "the "].map { $0 + term }.filter { final.contains(" " + $0 + " ") }
                }
            }
            guard !references.isEmpty else { return nil }
            // Keep the exact direction. The reference itself isn't another ingredient.
            read.recipes[0].drink.items.removeAll {
                $0.amount == nil && $0.componentID == nil && references.contains($0.name.placeWords)
            }
        }
        return read
    }

    /// The ordered photos may have supplied a cafe or a different recipe.
    /// Re-read each verified description on its own, never with a thumbnail,
    /// another page's directions or an unverified host caption.
    static func includeAlbumRecipes(in result: inout SocialFindings, source: String,
                                    caption: String, descriptions: [SocialEvidence], slides: [SocialEvidence] = []) {
        let before = result.recipes
        let cards = descriptions.filter { $0.text.contains(where: \.isNumber) }
        let captionHeading = result.isEmpty && cards.count == 1 && caption.count <= 72 &&
            !caption.contains(where: \.isNewline) &&
            !caption.contains(where: \.isNumber) && (caption.recipeContains(#"\b"# + SocialRecipeDrafts.preparation + "$") ||
                caption.recipeContains(SocialRecipeDrafts.drinkHeading)) ? caption : ""
        // Only authored headings retain page identity. An inferred
        // name or an ingredient that happens to contain it is insufficient.
        var pages = [String: Set<Int>]()
        for slide in slides where !descriptions.isEmpty {
            for line in slide.text.split(whereSeparator: \.isNewline).prefix(100) where line.count <= 80 {
                pages[albumTitle(String(line).socialTitleText), default: []].insert(slide.position)
            }
        }
        func measured(_ part: RecipePart) -> Set<String> {
            Set(part.items.filter { $0.amount != nil && !$0.unit.isEmpty }.map { $0.name.ingredientKey })
        }
        // Two drinks can use the same ingredients in different ratios.
        // Separate titled pages can share one dose. Without that page
        // boundary, every amount must differ. Never convert unknown units.
        func distinctFormula(_ card: RecipePart, from prior: RecipePart, count: Int, separate: Bool) -> Bool {
            guard prior.hasMethod, card.items.count == count, prior.items.count == count,
                  prior.steps.map(\.placeWords) != card.steps.map(\.placeWords) else { return false }
            var ratios = Set<Double>()
            for item in card.items {
                guard let current = item.amount, let old = prior.items.first(where: {
                    $0.name.ingredientKey == item.name.ingredientKey && $0.unit.ingredientKey == item.unit.ingredientKey
                })?.amount, old > 0, separate || current != old else { return false }
                // Scale uniformly for a larger serving and it is still one drink.
                ratios.insert((current / old * 1_000_000).rounded())
            }
            return ratios.count > 1
        }
        func include(_ isolated: SocialFindings, page: SocialEvidence? = nil) {
            guard !isolated.incomplete else { return }
            for var draft in isolated.recipes where draft.source == source && SocialReader.supportsAutomaticSave(draft) {
                let card = draft.drink
                let title = albumTitle(card.name)
                let items = measured(card)
                // A second list can dispute a complete serving without
                // supplying another method. Missing rows are not conflicts.
                if !card.hasMethod, draft.components.isEmpty, items.count >= 2 {
                    for index in result.recipes.indices {
                        let prior = result.recipes[index]
                        for part in [prior.drink] + prior.selected where part.hasMethod && albumTitle(part.name) == title {
                            if !items.isSubset(of: Set(part.items.map { $0.name.ingredientKey })) {
                                result.recipes[index].warn("Two cards use this name with different ingredients. Check the original.")
                            }
                        }
                    }
                    continue
                }
                guard draft.hasMeasuredParts else { continue }
                guard draft.components.allSatisfy({ part in
                    part.included && card.items.contains {
                        $0.componentID == part.id && $0.amount != nil && !$0.unit.isEmpty &&
                            $0.name.ingredientKey == part.name.ingredientKey
                    }
                }), ([card] + draft.components).allSatisfy({ part in
                    measured(part).count >= 2 && part.steps.allSatisfy(SocialRecipeDrafts.isInstruction) &&
                        !part.items.contains { $0.isMeasuredVessel || SocialRecipeDrafts.isNutrient($0) }
                }) else { continue }

                var repeated = false
                for index in result.recipes.indices {
                    let prior = result.recipes[index]
                    let parts = [prior.drink] + prior.components
                    if parts.contains(where: { albumTitle($0.name) == title }) {
                        // Only an unfinished, unlinked list can be expanded.
                        // A disagreement must never replace the prior method,
                        // identifiers or component links.
                        if prior.components.isEmpty && draft.components.isEmpty && !prior.drink.hasMethod &&
                            prior.drink.items.allSatisfy({ $0.componentID == nil && $0.savedVersionID == nil }) {
                            SocialRecipeDrafts.compareCard(card, to: &result.recipes[index])
                        } else {
                            for alternate in [card] + draft.components {
                                if let original = parts.first(where: { albumTitle($0.name) == albumTitle(alternate.name) }) {
                                    for warning in disagreements(original, alternate) { result.recipes[index].warn(warning) }
                                }
                            }
                        }
                        repeated = true
                        continue
                    }
                    for part in parts {
                        let priorTitle = albumTitle(part.name)
                        let listed = measured(part)
                        guard !listed.isDisjoint(with: items) else { continue }
                        let priorPages = pages[priorTitle] ?? []
                        let samePage = page.map { priorPages.contains($0.position) } == true
                        let separate = !priorPages.isEmpty && !samePage && page?.text.split(whereSeparator: \.isNewline)
                            .contains(where: { albumTitle(String($0)) == title }) == true
                        let longerName = " \(title) ".contains(" \(priorTitle) ") ||
                            " \(priorTitle) ".contains(" \(title) ")
                        if (longerName && !separate) || ((longerName || items.isSubset(of: listed)) &&
                            !distinctFormula(card, from: part, count: items.count, separate: separate)) {
                            repeated = true
                            if samePage { result.recipes[index].warn(albumTitleWarning) }
                        }
                    }
                }
                guard !repeated else { continue }
                guard result.recipes.count < 8 else { result.incomplete = true; return }
                if draft.warnings.isEmpty { draft.warn("Check the amounts and steps from the post.") }
                result.recipes.append(draft)
                if let page { pages[title, default: []].insert(page.position) }
            }
        }
        if caption.contains(where: \.isNumber) {
            include(SocialReader.read(source: source, caption: caption))
        }
        for block in cards {
            // Parse a single, self-contained card as a one-page document.
            // Retain its actual page number only for matching the original.
            let local = SocialEvidence(kind: .slide, position: 1, text: block.text)
            include(SocialReader.read(source: source, caption: captionHeading, supplemental: [local]), page: block)
        }
        if result.isEmpty, descriptions.count >= 2,
           let sequence = continuedRecipe(source: source, caption: caption, slides: slides, descriptions: descriptions) {
            include(sequence)
        }
        checkAlbumLabels(in: &result, slides: slides, descriptions: descriptions)
        guard before != result.recipes else { return }
        // A separately recovered page may depend on another card.
        SocialRecipeDrafts.checkNestedPreparations(in: &result)
        result.captionRecipe = nil
        result.draftSource = nil
        if result.recipes.count > 1 {
            for index in result.recipes.indices { result.recipes[index].multipleFromPost = true }
        }
    }

    /// An unverified host can corroborate a description, never complete
    /// one. Keep the combined reading only when every recipe was already
    /// complete on its own, with identical contents and no linked graph.
    static func albumFallback(_ combined: SocialFindings, source: String, caption: String,
                              descriptions: [SocialEvidence], host: [SocialEvidence]) -> SocialFindings {
        guard !host.isEmpty else { return combined }
        var verified = SocialReader.read(source: source, caption: caption, supplemental: descriptions)
        let offered = SocialReader.read(source: source, caption: "", supplemental: host)
        let cards = verified.recipes + offered.recipes
        if host.count == 1, !verified.recipes.isEmpty, !offered.recipes.isEmpty, !offered.incomplete, !verified.incomplete,
           cards.count == combined.recipes.count, Set(cards.map(\.drink.name.ingredientKey)).count == cards.count,
           cards.allSatisfy({ card in
               guard card.hasMeasuredParts, card.components.isEmpty, SocialReader.supportsAutomaticSave(card),
                     let other = combined.recipes.first(where: { $0.drink.name == card.drink.name }),
                     other.components.isEmpty, other.asComponent == card.asComponent,
                     other.drink.yield == card.drink.yield, other.drink.tools == card.drink.tools,
                     other.drink.alternatives == card.drink.alternatives else { return false }
               return disagreements(card.drink, other.drink).isEmpty
           }), !offered.recipes.contains(where: { extra in
               verified.recipes.contains { disagreements($0.drink, extra.drink).isEmpty }
           }) { return combined }
        for index in verified.recipes.indices {
            let original = verified.recipes[index].drink
            for alternate in offered.recipes where alternate.hasMeasuredParts &&
                alternate.drink.name.ingredientKey == original.name.ingredientKey {
                for warning in disagreements(original, alternate.drink) { verified.recipes[index].warn(warning) }
            }
        }
        verified.cafes = combined.cafes
        SocialRecipeDrafts.checkReadings(in: &verified, evidence: host)
        return verified
    }

    private func findings(_ post: SocialPublicPost, source: String, evidence: [SocialEvidence],
                          supporting: [SocialEvidence] = [], allowStreetRefinement: Bool = true,
                          allowDirectionAdditions: Bool = false, completeVideo: Bool = false) -> SocialFindings {
        let offered = offeredDetails(post)
        let details = offered + supporting
        let combined = details + evidence
        // A host thumbnail is often numbered 1 too. First interpret the
        // verified sequence without adding a synthetic first slide.
        let hasPages = post.album != nil && !evidence.isEmpty
        let album = hasPages && !details.isEmpty
        // A plain caption can contain a pin even after its tag was removed.
        let rejected = rejections(post, evidence: evidence + supporting)
        // A host thumbnail, note, or unrelated album caption is not a
        // second observation of the quantities on the requested post.
        let canExpand = allowDirectionAdditions && details.isEmpty && host?.incomplete != true
        // An early subtitle may be qualified or corrected by another track.
        let separated = completeVideo && details.isEmpty && host?.incomplete != true
            ? SocialRecipeDrafts.separatedSpokenList(post.caption, evidence) : nil
        var result = SocialReader.read(source: source, caption: post.caption, supplemental: separated ?? (album ? evidence : combined),
                                       allowDirectionAdditions: canExpand)
        // A share thumbnail has no place on the movie's timeline. Read
        // one measured serving from the movie alone, then let the share
        // challenge it. Leave the existing location evidence untouched.
        if !Task.isCancelled, !rejected.recipes, post.album == nil, post.movie != nil,
           !evidence.isEmpty, offered.contains(where: { $0.kind == .slide }) {
            var film = SocialReader.read(source: source, caption: post.caption, supplemental: evidence)
            SocialRecipeDrafts.checkReadings(in: &film, evidence: offered, caption: post.caption)
            if film.recipes.count == 1, var serving = film.recipes.first, serving.hasMeasuredParts {
                let previous = result.recipes.first
                // A label can introduce several rows. A different title
                // needs review even when every measurement agrees.
                let shareTitles = Set(offeredDetails(post, forNotices: true).compactMap { block -> String? in
                    let first = String(block.text.recipeTrim.prefix(while: { !$0.isNewline }))
                    return SocialRecipeDrafts.separateServingTitle(first)?.placeWords
                })
                let otherTitles = shareTitles.subtracting([serving.drink.name.placeWords])
                let differentTitle = !otherTitles.isEmpty
                if differentTitle || (result.recipes.count <= 1 && previous?.matchesVideo(serving) != true) {
                    // A single dose cannot displace an existing method.
                    if result.recipes.count == 1, let previous, previous.hasMeasuredParts,
                       serving.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count < 2 {
                        serving = previous
                    }
                    serving.warn(differentTitle ? "Check the drink name against the post." : SocialRecipeDrafts.mediaWarning)
                    // A label without an independent method can borrow
                    // the movie's ingredients and create a phantom card.
                    // Only keep a second recipe that also stands alone.
                    var verified = [serving]
                    if differentTitle, result.recipes.count > 1, let host {
                        let separate = host.read(source: source)
                        for var draft in separate.recipes where draft.hasMeasuredParts &&
                            otherTitles.contains(draft.drink.name.placeWords) &&
                            !verified.contains(where: { $0.drink.name.placeWords == draft.drink.name.placeWords }) {
                            draft.warn(SocialRecipeDrafts.mediaWarning)
                            verified.append(draft)
                        }
                    }
                    result.recipes = verified
                    result.captionRecipe = nil
                    result.draftSource = nil
                    result.earlierCardItems = nil
                    result.incomplete = true
                }
            }
        }
        // Do not assemble one fallback drink from different descriptions.
        // A separate recipe in each description can still be recovered.
        let separatePages = result.isEmpty && supporting.count > 1
        if separatePages { result.incomplete = true }
        if hasPages, !result.isEmpty || separatePages, !rejected.recipes {
            Self.includeAlbumRecipes(in: &result, source: source, caption: post.caption,
                                     descriptions: supporting, slides: evidence)
        }
        if album {
            let other = SocialReader.read(source: source, caption: post.caption, supplemental: details)
            if result.isEmpty && !separatePages {
                result = Self.albumFallback(other, source: source, caption: post.caption,
                                            descriptions: supporting, host: offered)
                Self.checkAlbumLabels(in: &result, slides: evidence, descriptions: supporting)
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
        if result.isEmpty, let host, !details.isEmpty || host.extendedTitle != nil, supporting.isEmpty {
            result = host.read(source: source)
            result.incomplete = true
        } else if let label = host?.extendedTitle {
            if !rejected.recipes, result.recipes.isEmpty, !result.cafes.isEmpty {
                // The original caption can identify the cafe while the
                // host provides a complete, independent drink recipe.
                SocialHostEvidence.includeTitleRecipe(label, source: source, in: &result)
                SocialRecipeDrafts.checkReadings(in: &result, evidence: combined + [label], caption: post.caption)
            } else {
                SocialRecipeDrafts.checkReadings(in: &result, evidence: [label])
            }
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
        rejected.apply(to: &result)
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
        SocialVenueTimeline.refine(&result, post: post, evidence: combined,
                                   allowStreetRefinement: allowStreetRefinement && host?.incomplete != true)
        rejected.apply(to: &result)
        result.cafes.removeAll { !post.permitsCafe($0.name) }
        result.incomplete = result.incomplete || post.missingDescription
        result.credit = post.credit
        for index in result.recipes.indices {
            result.recipes[index].creator = post.credit.handle
            guard !post.captionDoseConflicts.isEmpty else { continue }
            let parts = [result.recipes[index].drink] + result.recipes[index].components
            guard parts.contains(where: { post.captionDoseConflicts.contains($0.name.placeWords) }) else { continue }
            result.recipes[index].warn("Two versions of the caption give different amounts. Check the recipe before saving.")
            result.captionRecipe = nil
            result.draftSource = nil
        }
        return result
    }

}
#endif
