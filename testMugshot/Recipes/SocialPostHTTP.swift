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
            // Some video CDNs serve the text track with the movie's MIME.
            // Require a bounded, valid WebVTT document before using any text.
            case .subtitles: return ["text/vtt", "text/plain", "video/mp4", "application/octet-stream"].contains(type)
            case .redirect: return false
            }
        }
    }

    private let configuration: URLSessionConfiguration

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 25
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["User-Agent": "Mugshot/" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "iOS")]
        configuration = config
    }

    func post(_ link: SocialPostLink) async throws -> SocialPublicPost {
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        let page: SocialPostLink
        if link.isShort {
            var request = URLRequest(url: link.url.appendingPathComponent("", isDirectory: true))
            request.httpMethod = "HEAD"
            let response = try await send(request, part: .redirect)
            guard let location = response.location else { throw RecipeImportError.unsupported }
            page = try SocialPublicPost.destination(location, for: link)
        } else { page = link }
        guard let target = SocialPublicPost.detailURL(page) else {
            throw RecipeImportError.unsupported
        }
        var request = URLRequest(url: target)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let response = try await send(request, part: .page)
        try Task.checkCancellation()
        return try SocialPublicPost.parse(response.data, for: page, requested: link)
    }

    func photo(_ address: URL, from page: SocialPostLink) async throws -> Data {
        guard page.platform == .tiktok, !page.isShort, page.url.path.contains("/photo/"),
              SocialPublicPost.photoURL(address.absoluteString) == address else { throw RecipeImportError.unsupported }
        var request = URLRequest(url: address, timeoutInterval: 8)
        request.setValue("image/jpeg,image/png,image/webp", forHTTPHeaderField: "Accept")
        request.setValue(page.identity, forHTTPHeaderField: "Referer")
        return try await send(request, part: .photo).data
    }

    func subtitles(_ post: SocialPublicPost) async -> String? {
        guard post.page.platform == .tiktok, post.movie != nil, let address = post.subtitles,
              SocialPublicPost.movieURL(address.absoluteString, for: .tiktok) == address else { return nil }
        var request = URLRequest(url: address, timeoutInterval: 4)
        request.setValue("text/vtt", forHTTPHeaderField: "Accept")
        request.setValue(post.page.identity, forHTTPHeaderField: "Referer")
        guard let reply = try? await send(request, part: .subtitles) else { return nil }
        return Self.cueText(reply.data)
    }

    static func cueText(_ data: Data) -> String? {
        guard data.count <= Part.subtitles.limit, let text = String(data: data, encoding: .utf8),
              !text.contains("\0") else { return nil }
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\n "))
            .components(separatedBy: "\n\n").filter { !$0.recipeTrim.isEmpty }
        guard (2...257).contains(blocks.count), blocks.first == "WEBVTT" else { return nil }
        var lines = [String]()
        var previous = -1.0
        for block in blocks.dropFirst() {
            var rows = block.split(separator: "\n").map(String.init)[...]
            if rows.first?.recipeContains(#"^\d{1,5}$"#) == true { rows = rows.dropFirst() }
            guard (2...5).contains(rows.count), let times = rows.popFirst() else { return nil }
            let groups = times.recipeGroups(#"^(?:00:)?([0-2]\d):([0-5]\d\.\d{3}) --> (?:00:)?([0-2]\d):([0-5]\d\.\d{3})$"#).compactMap(Double.init)
            guard groups.count == 4 else { return nil }
            let start = groups[0] * 60 + groups[1], end = groups[2] * 60 + groups[3]
            let line = rows.joined(separator: " ").recipeTrim
            guard previous <= start, start < end, end <= SocialPublicPost.maxSeconds + 1, !line.isEmpty,
                  line.utf8.count <= 640, !line.recipeContains(#"[<>]|https?://|[\p{Cc}]"#) else { return nil }
            previous = start
            lines.append(line)
        }
        let joined = lines.joined(separator: " ")
        return joined.utf8.count <= 8192 ? joined : nil
    }

    /// Bound both the transfer and decoded dimensions. Inspect the actual
    /// image type before handing any public bytes to the text recognizer.
    static func slideText(_ data: Data) throws -> String {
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
        do { return try RecipeSourceLoader.recognizedText(in: image) }
        catch RecipeImportError.unreadable { return "" }
    }

    func download(_ post: SocialPublicPost, to file: URL) async throws {
        guard let address = post.movie,
              SocialPublicPost.movieURL(address.absoluteString, for: post.page.platform) == address,
              file.isFileURL else { throw RecipeImportError.unsupported }
        var request = URLRequest(url: address)
        request.setValue("video/mp4", forHTTPHeaderField: "Accept")
        request.setValue(post.page.identity, forHTTPHeaderField: "Referer")
        _ = try await send(request, part: .movie, to: file)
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

    private func send(_ request: URLRequest, part: Part, to file: URL? = nil) async throws -> Reply {
        try Task.checkCancellation()
        let (stream, end) = AsyncThrowingStream<Reply, Error>.makeStream()
        let receiver = try Receiver(part: part, file: file, end: end)
        let session = URLSession(configuration: configuration, delegate: receiver, delegateQueue: nil)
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
                  http.url == dataTask.originalRequest?.url, part.allows(http) else {
                failure = RecipeImportError.unavailable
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
                if let problem = failure ?? error { throw problem }
                guard accepted, part == .redirect || bytes > 0 else { throw RecipeImportError.unavailable }
                end.yield(reply)
                end.finish()
            } catch { end.finish(throwing: error) }
        }
    }
}
#endif
