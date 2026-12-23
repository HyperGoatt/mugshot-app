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
    typealias Progress = @MainActor @Sendable (Int, Int) -> Void
    private let load: Load
    private let inspect: Inspect
    private let photo: Photo
    private let subtitles: Subtitles
    private var cached: SocialPublicPost?

    init() {
        let http = SocialPostHTTP()
        load = { try await http.post($0) }
        photo = { try await http.photo($0, from: $1) }
        subtitles = { await http.subtitles($0) }
        inspect = { post in
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("MugshotRead-" + UUID().uuidString + ".mp4")
            try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            defer { try? FileManager.default.removeItem(at: file) }
            try await http.download(post, to: file)
            try Task.checkCancellation()
            return try await SocialMovieReader.readPost(file)
        }
    }

    init(load: @escaping Load, photo: @escaping Photo = { _, _ in throw RecipeImportError.unsupported },
         subtitles: @escaping Subtitles = { _ in nil },
         inspect: @escaping Inspect) {
        self.load = load
        self.photo = photo
        self.subtitles = subtitles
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
        let post: SocialPublicPost
        if let cached { post = cached }
        else { post = try await load(link) }
        cached = nil
        try check()
        let source = link.url.absoluteString
        guard post.credit.valid(for: source), post.credit.canonical == post.page.identity else {
            throw RecipeImportError.unsupported
        }
        if let album = post.album {
            let result = try await readPhotos(album, post: post, source: source, progress: progress, check: check)
            try check()
            return result
        }
        let written = Self.findings(post, source: source, evidence: [])
        let useful = !written.isEmpty && written.recipes.allSatisfy { draft in
            draft.hasMeasuredParts || (draft.multipleFromPost == true && draft.canSave &&
                draft.drink.hasMethod && draft.drink.items.contains { $0.amount != nil })
        }
        if useful, !finalOnly, post.movie != nil {
            cached = post
            return Reading(findings: written, stage: .caption)
        }
        do {
            guard post.movie != nil else { throw RecipeImportError.unavailable }
            try check()
            async let track = !useful && post.subtitles != nil ? subtitles(post) : nil
            let result = try await inspect(post)
            let narration = await track
            try check()
            guard result.framesDecoded > 0 else { throw RecipeImportError.unreadable }
            let extra = Self.evidence(from: result, narration: narration)
            var findings = Self.findings(post, source: source, evidence: extra)
            if findings.isEmpty, narration != nil {
                findings = Self.findings(post, source: source, evidence: Self.evidence(from: result))
            }
            if result.incomplete || (!useful && (!findings.cafes.isEmpty || findings.recipes.contains(where: \.isCompleteForSocialSave))) {
                findings.incomplete = true
            }
            var signs = [String: String]()
            for place in findings.cafes {
                signs[place.name] = SocialPostReader.Post.sign(for: place.name, in: extra)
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
            await progress?(first, pages.count)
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
                if offset == 0 { await progress?(index + 1, pages.count) }
            }
        }
        try check()
        var found = Self.findings(post, source: source, evidence: evidence)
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
