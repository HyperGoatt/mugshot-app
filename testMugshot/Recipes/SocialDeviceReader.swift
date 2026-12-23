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
    private let load: Load
    private let inspect: Inspect
    private var cached: SocialPublicPost?

    init() {
        let http = SocialPostHTTP()
        load = { try await http.post($0) }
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

    init(load: @escaping Load, inspect: @escaping Inspect) {
        self.load = load
        self.inspect = inspect
    }

    func read(_ link: SocialPostLink, owner: String, inbox: RecipeInbox, finalOnly: Bool) async throws -> Reading {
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
        let written = Self.findings(post, source: source, evidence: [])
        let useful = !written.isEmpty && written.recipes.allSatisfy(\.hasMeasuredParts)
        if useful, !finalOnly, post.movie != nil {
            cached = post
            return Reading(findings: written, stage: .caption)
        }
        do {
            guard post.movie != nil else { throw RecipeImportError.unavailable }
            try check()
            let result = try await inspect(post)
            try check()
            guard result.framesDecoded > 0 else { throw RecipeImportError.unreadable }
            let extra = Self.evidence(from: result)
            var findings = Self.findings(post, source: source, evidence: extra)
            if result.incomplete || (!useful && !findings.isEmpty) { findings.incomplete = true }
            var signs = [String: String]()
            for place in findings.cafes {
                signs[place.name] = SocialPostReader.Post.sign(for: place.name, in: extra)
            }
            try check()
            let stage: Reading.Stage = result.incomplete ? .partial : result.speechUnavailable ? .frames : .video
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

    private static func findings(_ post: SocialPublicPost, source: String, evidence: [SocialEvidence]) -> SocialFindings {
        var result = SocialReader.read(source: source, caption: post.caption, supplemental: evidence)
        result.credit = post.credit
        for index in result.recipes.indices { result.recipes[index].creator = post.credit.handle }
        return result
    }

    private static func evidence(from result: SocialMovieReader.Result) -> [SocialEvidence] {
        var extra = result.evidence.filter { $0.kind == .frame && $0.text.utf8.count <= 640 }
        // Apple Speech can divide quantities and directions across utterances.
        let speech = result.evidence.filter { $0.kind == .speech }.map(\.text).joined(separator: " ")
        if !speech.isEmpty, speech.utf8.count <= 8192 {
            extra.append(.init(kind: .speech, position: 0, text: speech))
        }
        return extra
    }
}
#endif
