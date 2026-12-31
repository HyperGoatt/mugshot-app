#if DEBUG
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Each import has its own ephemeral, signed-out session. The page and its
/// playback request can use ordinary in-memory site cookies during this read.
/// No browser credentials, shared cookie jar, disk HTTP cache or JS execution.
struct SocialPostHTTP {
    enum Part {
        case redirect, page, movie, photo, subtitles
        var limit: Int {
            switch self {
            case .redirect: 0
            case .page: SocialPublicPost.pageLimit
            case .movie: SocialFiles.movieLimit
            case .photo: 4 * 1024 * 1024
            case .subtitles: 65_536
            }
        }

        func allows(_ response: HTTPURLResponse) -> Bool {
            if self == .redirect { return [301, 302, 303, 307, 308].contains(response.statusCode) }
            guard response.statusCode == 200, response.expectedContentLength <= limit,
                  let type = response.mimeType?.lowercased() else { return false }
            switch self {
            case .page: return type == "text/html" || type == "application/xhtml+xml"
            case .movie: return type == "video/mp4" || type == "application/octet-stream"
            case .photo: return ["image/jpeg", "image/png", "image/webp"].contains(type)
            // The CDN can serve a time-coded JSON or WebVTT track with
            // the movie's MIME. Validate the document before using it.
            case .subtitles: return ["text/vtt", "text/plain", "application/json", "video/mp4", "application/octet-stream"].contains(type)
            case .redirect: return false
            }
        }

        /// Only an empty transfer from a temporarily unavailable CDN can
        /// use the post's other URL. Never retry a refusal, redirect, rate
        /// limit, wrong MIME, size failure or partially transferred movie.
        func canRetry(bytes: Int, status: Int? = nil, error: URLError.Code? = nil) -> Bool {
            guard bytes == 0, self == .movie || self == .subtitles else { return false }
            if let status { return [408, 500, 502, 503, 504].contains(status) }
            guard let error else { return false }
            return [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost, .timedOut].contains(error)
        }
    }

    private let configuration: URLSessionConfiguration
    private let validate: @Sendable () throws -> Void

    init(testProtocol: URLProtocol.Type? = nil, validate: @escaping @Sendable () throws -> Void = {}) {
        self.validate = validate
        let config = URLSessionConfiguration.ephemeral
        if let testProtocol { config.protocolClasses = [testProtocol] }
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": "Mugshot/" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "iOS")]
        configuration = config
    }

    func post(_ link: SocialPostLink, matching prior: SocialPreviewCredit? = nil,
              check: @Sendable () throws -> Void = {}) async throws -> SocialPublicPost {
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        if let prior, !prior.valid(for: link.url.absoluteString) { throw RecipeImportError.unreadable }
        let page: SocialPostLink
        if link.isShort {
            var request = URLRequest(url: link.url.appendingPathComponent("", isDirectory: true))
            request.httpMethod = "HEAD"
            let response = try await send(request, part: .redirect)
            guard let location = response.location else { throw RecipeImportError.unsupported }
            page = try SocialPublicPost.destination(location, for: link)
            // Sharing can pause or the active owner can change during HEAD.
            try check()
        } else { page = link }
        // A previously verified share can only request that exact post.
        // Compare before converting a photo path to its detail-page form.
        if let prior, prior.canonical != page.identity { throw RecipeImportError.unreadable }
        guard let target = SocialPublicPost.detailURL(page) else {
            throw RecipeImportError.unsupported
        }
        var request = URLRequest(url: target)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let response = try await send(request, part: .page)
        try Task.checkCancellation()
        let post = try SocialPublicPost.parse(response.data, for: page, requested: link)
        // A Reel's canonical path omits its creator. Verify the public
        // metadata against the original handle before releasing media URLs.
        if let prior, prior != post.credit { throw RecipeImportError.unreadable }
        return post
    }

    func photo(_ address: URL, from page: SocialPostLink) async throws -> Data {
        guard page.platform == .tiktok, !page.isShort, page.url.path.contains("/photo/"),
              SocialPublicPost.photoURL(address.absoluteString) == address else { throw RecipeImportError.unsupported }
        return try await image(address, from: page)
    }

    func cover(_ post: SocialPublicPost) async throws -> Data {
        guard !post.page.isShort, SocialPublicPost.supports(post.page), post.album == nil,
              let url = post.cover, SocialPublicPost.coverURL(url.absoluteString, for: post.page.platform) == url else {
            throw RecipeImportError.unsupported
        }
        return try await image(url, from: post.page)
    }

    private func image(_ address: URL, from page: SocialPostLink) async throws -> Data {
        var request = URLRequest(url: address, timeoutInterval: 8)
        request.setValue("image/jpeg,image/png,image/webp", forHTTPHeaderField: "Accept")
        request.setValue(page.identity, forHTTPHeaderField: "Referer")
        // A trickle of bytes resets an idle timeout. Bound the whole
        // transfer too so one slow image cannot use the full album budget.
        return try await send(request, part: .photo, timeout: request.timeoutInterval).data
    }

    func subtitles(_ post: SocialPublicPost) async -> String? {
        let result = await cues(post)
        return result.isEmpty ? nil : result.map(\.text).joined(separator: " ")
    }

    func cues(_ post: SocialPublicPost) async -> [SocialEvidence] {
        guard post.album == nil, let address = post.subtitles,
              let reply = try? await media(address, alternate: post.subtitleAlternate, from: post.page, part: .subtitles)
        else { return [] }
        return Self.cues(reply.data, duration: post.duration ?? SocialPublicPost.maxSeconds)
    }

    static func cueText(_ data: Data) -> String? {
        let result = cues(data)
        return result.isEmpty ? nil : result.map(\.text).joined(separator: " ")
    }

    private struct CaptionTrack: Decodable {
        struct Cue: Decodable {
            let text: String
            let startTime: Int
            let endTime: Int
            enum CodingKeys: String, CodingKey {
                case text, startTime = "start_time", endTime = "end_time"
            }
        }
        let utterances: [Cue]
    }

    /// Apply the same text policy to cues in a movie and a sidecar.
    /// Wrapped lines are ordinary whitespace, not new transcript sources.
    static func cueText(_ text: String, preservingLines: Bool = false) -> String? {
        guard text.utf8.count <= 640 else { return nil }
        let line = text.replacingOccurrences(of: #"[ \t\r\n]+"#, with: " ", options: .regularExpression)
        guard !line.recipeContains(#"[<>]|:\s*//|[\p{Cc}\u202a-\u202e\u2066-\u2069]"#) else { return nil }
        return (preservingLines ? text : line).recipeTrim
    }

    /// Both formats use the same timing, per-cue and total text budget.
    /// No other text fields from the track enter the evidence.
    static func cues(_ data: Data, duration: Double = SocialPublicPost.maxSeconds) -> [SocialEvidence] {
        guard !Task.isCancelled, data.count <= Part.subtitles.limit, duration > 0, duration <= SocialPublicPost.maxSeconds,
              let text = String(data: data, encoding: .utf8), !text.contains("\0") else { return [] }
        let body = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\n\r\t "))
        let track: [CaptionTrack.Cue]
        if body.first == "{" {
            guard let captions = try? JSONDecoder().decode(CaptionTrack.self, from: Data(body.utf8)) else { return [] }
            track = captions.utterances
        } else {
            track = webVTT(body)
        }
        guard (1...1024).contains(track.count) else { return [] }
        let limit = Int((duration + 1) * 1000)
        var result = [SocialEvidence]()
        var previous = 0
        var bytes = 0
        for cue in track {
            // Some creator captions wrap within one timed cue. Count the
            // original bytes first, then keep each cue as one line.
            guard !Task.isCancelled, previous <= cue.startTime, cue.startTime < cue.endTime, cue.endTime <= limit,
                  cue.text.utf8.count <= 640 else { return [] }
            bytes += cue.text.utf8.count + (result.isEmpty ? 0 : 1)
            guard bytes <= 24 * 1024 else { return [] }
            guard let line = cueText(cue.text), !line.isEmpty else { return [] }
            previous = cue.startTime
            result.append(.init(kind: .speech, position: cue.startTime / 1000, text: line))
        }
        return result
    }

    private static func webVTT(_ text: String) -> [CaptionTrack.Cue] {
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n\n").filter { !$0.recipeTrim.isEmpty }
        guard (2...1025).contains(blocks.count), let header = blocks.first, header.utf8.count <= 1024,
              header.recipeContains(#"^WEBVTT(?:[ \t]|\n|$)"#), !header.contains("-->") else { return [] }
        var result = [CaptionTrack.Cue]()
        for block in blocks.dropFirst() {
            guard !Task.isCancelled, block.utf8.count <= 2048 else { return [] }
            var rows = block.split(separator: "\n").map(String.init)[...]
            if let first = rows.first, first.recipeContains(#"^(?:NOTE(?:[ \t].*)?|STYLE|REGION)$"#),
               !block.contains("-->") { continue }
            if rows.first?.recipeContains(#"^[a-z0-9._-]{1,64}$"#) == true { rows = rows.dropFirst() }
            guard (2...5).contains(rows.count), let times = rows.popFirst(), times.utf8.count <= 320 else { return [] }
            let clock = #"(?:00:)?([0-5]\d):([0-5]\d)\.(\d{3})"#
            let settings = #"(?:[ \t]+(?:line|position|size|align|vertical|region):[a-z0-9.,%_-]{1,40}){0,6}"#
            let values = times.recipeTrim.recipeGroups("^" + clock + #"[ \t]+-->[ \t]+"# + clock + settings + "$").compactMap(Int.init)
            guard values.count == 6 else { return [] }
            let start = values[0] * 60_000 + values[1] * 1000 + values[2]
            let end = values[3] * 60_000 + values[4] * 1000 + values[5]
            let spoken = spokenText(in: rows.joined(separator: " "))
            guard let line = spokenLine(spoken, start: start, end: end) else { return [] }
            result.append(.init(text: line, startTime: start, endTime: end))
        }
        return result
    }

    /// Embedded and separate WebVTT share the same language, voice,
    /// styling and clock rules. Preserve lines within one printed card.
    static func webSubtitleText(_ text: String, start: Int, end: Int) -> String? {
        guard text.utf8.count <= 640,
              let words = spokenLine(spokenText(in: text), start: start, end: end) else { return nil }
        return cueText(words, preservingLines: true)
    }

    private static let wordTime = try? NSRegularExpression(
        pattern: #"<(?:00:)?([0-5][0-9]):([0-5][0-9])\.([0-9]{3})>"#)

    /// A word clock can mark a visible boundary, never supply one. Parse it
    /// before removing styling so markup cannot manufacture a valid clock.
    private static func spokenLine(_ text: String, start: Int, end: Int) -> String? {
        func plain(_ part: String) -> String {
            part.replacingOccurrences(of: #"</?(?:b|i|u|c(?:\.[\w-]+)*)>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
        }
        let raw = text as NSString
        guard text.contains("<"), let times = wordTime?.matches(in: text, range: NSRange(location: 0, length: raw.length)),
              !times.isEmpty else { return plain(text) }
        var pieces = [String]()
        var cursor = 0
        var previous = start
        for time in times {
            let values = (1...3).compactMap { Int(raw.substring(with: time.range(at: $0))) }
            guard values.count == 3 else { return nil }
            let value = values[0] * 60_000 + values[1] * 1000 + values[2]
            guard previous < value, value < end else { return nil }
            previous = value
            pieces.append(plain(raw.substring(with: NSRange(location: cursor, length: time.range.location - cursor))))
            cursor = NSMaxRange(time.range)
        }
        pieces.append(plain(raw.substring(from: cursor)))
        var line = pieces[0]
        for index in times.indices {
            let left = pieces[index]
            let right = pieces[index + 1]
            guard left.contains(where: { $0.isLetter || $0.isNumber }),
                  right.contains(where: { $0.isLetter || $0.isNumber }),
                  left.last?.isWhitespace == true || right.first?.isWhitespace == true,
                  !(left.recipeTrim.recipeContains(#"\p{N}\h*[.,/⁄+-]?$"#) &&
                    right.recipeTrim.recipeContains(#"^[.,/⁄+-]?\h*\p{N}"#)) else { return nil }
            // The shared byte limits run before whitespace normalization.
            // Charge every ASCII marker at its original width.
            line += String(repeating: " ", count: times[index].range.length) + right
        }
        return line
    }

    /// Only unwrap annotations that span the entire cue. The speaker label
    /// is not evidence of a place. A voice closing tag is optional in this
    /// position. Multiple voices or unknown markup fail the common cue check.
    private static func spokenText(in cue: String) -> String {
        guard cue.contains("<") else { return cue }
        var text = cue.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        let voice = #"^<v(?:\.[\w-]{1,24}){0,3}[ \t]{1,4}[\p{L}\p{N}][\p{L}\p{M}\p{N} ._'’-]{0,79}>"#
        if let tag = text.range(of: voice, options: .regularExpression) {
            text.removeSubrange(tag)
            if text.hasSuffix("</v>") { text.removeLast(4) }
            text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        }
        let language = #"^<lang(?:\.[\w-]{1,24}){0,3}[ \t]{1,4}[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8}){0,5}>"#
        if text.hasSuffix("</lang>"), let tag = text.range(of: language, options: .regularExpression) {
            text.removeSubrange(tag)
            text.removeLast(7)
        }
        return text
    }

    /// Bound both the transfer and decoded dimensions. Inspect the actual
    /// image type before handing any public bytes to the text recognizer.
    static func slideText(_ data: Data, inspect: (CGImage, String) -> Void = { _, _ in }) throws -> String {
        guard !data.isEmpty, data.count <= Part.photo.limit,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.jpeg, .png, .webP].contains(where: { $0.identifier == type }),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(width), (1...8192).contains(height), width * height <= 24_000_000
        else { throw RecipeImportError.unsupported }
        let image = try RecipeSourceLoader.thumbnail(data, size: 2048)
        let text: String
        do { text = try RecipeSourceLoader.recognizedText(in: image, detectLanguage: true) }
        catch RecipeImportError.unreadable { text = "" }
        inspect(image, text)
        return text
    }

    func download(_ post: SocialPublicPost, to file: URL) async throws {
        guard let address = post.movie, file.isFileURL else { throw RecipeImportError.unsupported }
        _ = try await media(address, alternate: post.movieAlternate, from: post.page, part: .movie, to: file)
        try Task.checkCancellation()
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard let prefix = try input.read(upToCount: 12), Self.isMovie(prefix) else {
            throw RecipeImportError.unsupported
        }
    }

    /// Require the ISO base media file signature before AVFoundation opens
    /// a local file. Never pass a disguised playlist or an HTML challenge.
    static func isMovie(_ header: Data) -> Bool {
        guard header.count >= 12, header.dropFirst(4).prefix(4).elementsEqual("ftyp".utf8) else { return false }
        let length = header.prefix(4).reduce(0) { $0 * 256 + Int($1) }
        return (16...SocialFiles.movieLimit).contains(length)
    }

    private struct Reply: Sendable {
        var location: String?
        var data = Data()
    }

    private struct EmptyTransfer: Error {
        var underlying: URLError?
    }

    private func media(_ primary: URL, alternate: URL?, from page: SocialPostLink,
                       part: Part, to file: URL? = nil) async throws -> Reply {
        guard !page.isShort, SocialPublicPost.supports(page), part == .movie || part == .subtitles else {
            throw RecipeImportError.unsupported
        }
        // The alternate shares the original wall-clock budget. Preserve
        // the last actual network error for the foreground retry policy.
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(part == .movie ? configuration.timeoutIntervalForResource : 8)
        var networkError: URLError?
        for address in [primary, alternate].compactMap({ $0 }) {
            try Task.checkCancellation()
            guard SocialPublicPost.movieURL(address.absoluteString, for: page.platform) == address else {
                throw RecipeImportError.unsupported
            }
            let remaining = clock.now.duration(to: deadline).components
            let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
            guard seconds > 0 else { throw URLError(.timedOut) }
            var request = URLRequest(url: address, timeoutInterval: min(seconds, part == .movie ? 12 : 4))
            request.setValue(part == .movie ? "video/mp4" : "text/vtt, application/json", forHTTPHeaderField: "Accept")
            request.setValue(page.identity, forHTTPHeaderField: "Referer")
            do { return try await send(request, part: part, to: file, timeout: seconds) }
            catch let failure as EmptyTransfer { networkError = failure.underlying ?? networkError }
        }
        if let networkError { throw networkError }
        throw RecipeImportError.unavailable
    }

    private func send(_ request: URLRequest, part: Part, to file: URL? = nil, timeout: TimeInterval? = nil) async throws -> Reply {
        try Task.checkCancellation()
        // Different parts can load concurrently. Never mutate the shared
        // session configuration when setting a remaining time budget.
        guard let config = configuration.copy() as? URLSessionConfiguration else { throw RecipeImportError.unavailable }
        if let timeout { config.timeoutIntervalForResource = timeout }
        // Recheck the library before starting any request, including a
        // retry on the alternate host or a concurrent caption track.
        try validate()
        try Task.checkCancellation()
        let (stream, end) = AsyncThrowingStream<Reply, Error>.makeStream()
        let receiver = try Receiver(part: part, file: file, end: end)
        let session = URLSession(configuration: config, delegate: receiver, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        task.resume()
        for try await reply in stream {
            try Task.checkCancellation()
            return reply
        }
        try Task.checkCancellation()
        throw RecipeImportError.unavailable
    }

    /// URLSession uses a serial delegate queue. Only callbacks on that queue
    /// mutate the response state. Enforce the limit even for chunked bodies.
    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let part: Part
        let output: FileHandle?
        let end: AsyncThrowingStream<Reply, Error>.Continuation
        private var reply = Reply()
        private var bytes = 0
        private var accepted = false
        private var failure: Error?

        init(part: Part, file: URL?, end: AsyncThrowingStream<Reply, Error>.Continuation) throws {
            self.part = part
            self.output = try file.map { try FileHandle(forWritingTo: $0) }
            self.end = end
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            // Fetch the original response. Only the short-link step can use
            // its Location, after revalidating the platform and video path.
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            guard !accepted, let http = response as? HTTPURLResponse,
                  http.url == dataTask.originalRequest?.url else {
                failure = RecipeImportError.unavailable
                completionHandler(.cancel)
                return
            }
            guard part.allows(http) else {
                let transient = http.value(forHTTPHeaderField: "Retry-After") == nil &&
                    part.canRetry(bytes: bytes, status: http.statusCode)
                failure = transient ? EmptyTransfer() : RecipeImportError.unavailable
                completionHandler(.cancel)
                return
            }
            accepted = true
            if part == .redirect { reply.location = http.value(forHTTPHeaderField: "Location") }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard accepted, failure == nil, data.count <= part.limit - bytes else {
                failure = RecipeImportError.tooLarge
                dataTask.cancel()
                return
            }
            bytes += data.count
            do {
                if let output { try output.write(contentsOf: data) }
                else { reply.data.append(data) }
            } catch {
                failure = error
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            do {
                try output?.close()
                if let failure { throw failure }
                // A URLSession failure may arrive before the first body
                // callback even though the server has already begun sending.
                if !accepted, task.response == nil, task.countOfBytesReceived == 0,
                   let network = error as? URLError, part.canRetry(bytes: bytes, error: network.code) {
                    throw EmptyTransfer(underlying: network)
                }
                if let error { throw error }
                guard accepted, part == .redirect || bytes > 0 else { throw RecipeImportError.unavailable }
                end.yield(reply)
                end.finish()
            } catch { end.finish(throwing: error) }
        }
    }
}
#endif
