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
    typealias Subtitles = @Sendable (SocialPublicPost) async -> String?
    typealias VenueSearch = @MainActor @Sendable (String) async throws -> [SocialMapPlace]
    enum Activity: Equatable, Sendable {
        case opening, location, video
        case photos(done: Int, total: Int)
    }
    typealias Progress = @MainActor @Sendable (Activity) -> Void
    private let load: Load
    private let inspect: Inspect
    private let photo: Photo
    private let subtitles: Subtitles
    private let searchVenue: VenueSearch
    private var cached: (post: SocialPublicPost, narration: String?)?

    init() {
        let http = SocialPostHTTP()
        load = { try await http.post($0) }
        photo = { try await http.photo($0, from: $1) }
        subtitles = { await http.subtitles($0) }
        searchVenue = { try await SocialMapLookup.search($0) }
        inspect = { post in
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("MugshotRead-" + UUID().uuidString + ".mp4")
            try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            defer { try? FileManager.default.removeItem(at: file) }
            try await http.download(post, to: file)
            try Task.checkCancellation()
            return try await SocialMovieReader.readPost(file, lookForTitle: post.taggedCity != nil)
        }
    }

    init(load: @escaping Load, photo: @escaping Photo = { _, _ in throw RecipeImportError.unsupported },
         subtitles: @escaping Subtitles = { _ in nil },
         searchVenue: @escaping VenueSearch = { _ in [] },
         inspect: @escaping Inspect) {
        self.load = load
        self.photo = photo
        self.subtitles = subtitles
        self.searchVenue = searchVenue
        self.inspect = inspect
    }

    func read(_ link: SocialPostLink, owner: String, inbox: RecipeInbox, finalOnly: Bool,
              progress: Progress? = nil) async throws -> Reading {
        func check() throws {
            try Task.checkCancellation()
            guard try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
        }
        try check()
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        var loaded: SocialPublicPost
        var timedCaption = cached?.narration
        if let cached { loaded = cached.post }
        else { loaded = try await load(link) }
        cached = nil
        try check()
        let source = link.url.absoluteString
        guard loaded.credit.valid(for: source), loaded.credit.canonical == loaded.page.identity else {
            throw RecipeImportError.unsupported
        }
        // A place tag can refer to a district or a non-coffee business.
        // A failed supplemental lookup must never prevent reading the movie.
        if var venue = loaded.venueToCheck {
            loaded.venueToCheck = nil
            if Self.findings(loaded, source: source, evidence: []).isEmpty {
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
            let result = try await readPhotos(album, post: loaded, source: source, progress: progress, check: check)
            try check()
            return result
        }
        var written = Self.findings(loaded, source: source, evidence: [])
        if written.isEmpty, let cafe = try await cityCafe(loaded, evidence: [], progress: progress, check: check) {
            loaded.taggedCafe = cafe
            written.includeTaggedCafe(cafe)
        }
        // A timed caption can introduce a shop before Vision finishes. Use
        // only an explicit name in the tagged town with one exact listing.
        // Never call a text-only result a checked movie or save it silently.
        let previewTrack = written.isEmpty && !finalOnly && loaded.movie != nil &&
            loaded.taggedCity != nil && loaded.subtitles != nil && loaded.taggedCafe == nil
        if previewTrack {
            timedCaption = await subtitles(loaded)
            try check()
            if let timedCaption, timedCaption.utf8.count <= 8192 {
                let speech = [SocialEvidence(kind: .speech, position: 0, text: timedCaption)]
                if Self.findings(loaded, source: source, evidence: speech).isEmpty,
                   let cafe = try await cityCafe(loaded, evidence: speech, progress: progress, check: check,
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
        if useful, !finalOnly, post.movie != nil {
            cached = (post, timedCaption)
            return Reading(findings: written, stage: .caption)
        }
        do {
            guard post.movie != nil else { throw RecipeImportError.unavailable }
            await progress?(.video)
            try check()
            let previous = timedCaption
            async let track = !useful && !previewTrack && post.subtitles != nil ? subtitles(post) : previous
            let result = try await inspect(post)
            let narration = await track
            try check()
            guard result.framesDecoded > 0 else { throw RecipeImportError.unreadable }
            let extra = Self.evidence(from: result, narration: narration)
            var findings = Self.findings(post, source: source, evidence: extra)
            if findings.isEmpty, narration != nil {
                findings = Self.findings(post, source: source, evidence: Self.evidence(from: result))
            }
            if findings.isEmpty, let shop = try await cityCafe(post, evidence: extra, progress: progress, check: check) {
                findings.includeTaggedCafe(shop)
            } else if !useful && (!findings.cafes.isEmpty || findings.recipes.contains(where: \.isCompleteForSocialSave)) {
                findings.incomplete = true
            }
            findings.incomplete = findings.incomplete || result.incomplete
            var signs = [String: String]()
            for place in findings.cafes {
                if place.tag?.cityOnly == true {
                    // The line below a title is often unrelated narration.
                    // Show the moment where the actual name appears.
                    let name = " " + place.name.placeWords + " "
                    if let frame = extra.first(where: {
                        $0.kind == .frame && (" " + $0.text.placeWords + " ").contains(name)
                    }) {
                        signs[place.name] = String(format: "Name on screen · %d:%02d", frame.position / 60, frame.position % 60)
                    }
                } else {
                    signs[place.name] = SocialPostReader.Post.sign(for: place.name, in: extra)
                }
            }
            try check()
            let stage: Reading.Stage = result.incomplete ? .partial :
                result.speechUnavailable && narration == nil ? .frames : .video
            return Reading(findings: findings, stage: stage, signs: signs)
        } catch {
            try check()
            if error is CancellationError { throw error }
            // The creator's measured caption remains available for explicit
            // confirmation even if the movie is too large or no longer served.
            guard useful else { throw error }
            return Reading(findings: written, stage: .captionOnly)
        }
    }

    /// Search only for an extracted business name and a typed city from
    /// this same public post. Keep the results so the sheet needn't repeat
    /// the query. Even one exact address requires an explicit confirmation.
    private func cityCafe(_ post: SocialPublicPost, evidence: [SocialEvidence],
                          progress: Progress?, check: () throws -> Void, introductionOnly: Bool = false) async throws -> SocialCafe? {
        guard post.taggedCafe == nil, let city = post.taggedCity,
              var shop = SocialCafeTag.cityClue(city, caption: post.caption, evidence: evidence, introductionOnly: introductionOnly)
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
    private func readPhotos(_ album: SocialPublicPost.Album, post: SocialPublicPost, source: String,
                            progress: Progress?, check: () throws -> Void) async throws -> Reading {
        let pages = album.pages
        guard (1...10).contains(pages.count), post.movie == nil else { throw RecipeImportError.unsupported }
        let fetch = photo
        @Sendable func loadPage(_ index: Int) async -> Result<Data, Error>? {
            guard index < pages.count else { return nil }
            do {
                try Task.checkCancellation()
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
        var found = Self.findings(post, source: source, evidence: evidence)
        if found.isEmpty, let shop = try await cityCafe(post, evidence: evidence, progress: progress, check: check) {
            found.includeTaggedCafe(shop)
        }
        guard checked > 0 else {
            guard !found.isEmpty else { throw failure ?? RecipeImportError.unavailable }
            found.incomplete = true
            return Reading(findings: found, stage: .captionOnly)
        }
        let partial = album.truncated || checked != pages.count
        found.incomplete = found.incomplete || partial
        return Reading(findings: found, stage: partial ? .partial : .photos)
    }

    private static func findings(_ post: SocialPublicPost, source: String, evidence: [SocialEvidence]) -> SocialFindings {
        var result = SocialReader.read(source: source, caption: post.caption, supplemental: evidence)
        if let tagged = post.taggedCafe { result.includeTaggedCafe(tagged) }
        result.credit = post.credit
        for index in result.recipes.indices { result.recipes[index].creator = post.credit.handle }
        return result
    }

    private static func evidence(from result: SocialMovieReader.Result, narration: String? = nil) -> [SocialEvidence] {
        var extra = result.evidence.filter { $0.kind == .frame && $0.text.utf8.count <= 640 }
        // Apple Speech can divide quantities and directions across utterances.
        let speech = narration ?? result.evidence.filter { $0.kind == .speech }.map(\.text).joined(separator: " ")
        if !speech.isEmpty, speech.utf8.count <= 8192 {
            extra.append(.init(kind: .speech, position: 0, text: speech))
        }
        return extra
    }
}
#endif
