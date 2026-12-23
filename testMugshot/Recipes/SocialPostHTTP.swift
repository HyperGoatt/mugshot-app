#if DEBUG
import Foundation

/// Each import has its own ephemeral, signed-out session. The page and its
/// playback request can use ordinary in-memory site cookies during this read.
/// No browser credentials, shared cookie jar, disk HTTP cache or JS execution.
struct SocialPostHTTP {
    enum Part {
        case redirect, page, movie
        var limit: Int {
            switch self {
            case .redirect: 0
            case .page: SocialPublicPost.pageLimit
            case .movie: SocialFiles.movieLimit
            }
        }

        func allows(_ response: HTTPURLResponse) -> Bool {
            if self == .redirect { return [301, 302, 303, 307, 308].contains(response.statusCode) }
            guard response.statusCode == 200, response.expectedContentLength <= limit,
                  let type = response.mimeType?.lowercased() else { return false }
            switch self {
            case .page: return type == "text/html" || type == "application/xhtml+xml"
            case .movie: return type == "video/mp4" || type == "application/octet-stream"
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
        guard !page.isShort, let target = URL(string: page.identity + (page.platform == .instagram ? "/" : "")) else {
            throw RecipeImportError.unsupported
        }
        var request = URLRequest(url: target)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let response = try await send(request, part: .page)
        try Task.checkCancellation()
        return try SocialPublicPost.parse(response.data, for: page, requested: link)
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
