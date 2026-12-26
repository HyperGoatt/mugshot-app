import Foundation
import ImageIO
import UIKit
@preconcurrency import Vision

enum RecipeSourceLoader {
    static let imageLimit = 12 * 1024 * 1024

    /// Decode once at the size we need, even when the Photos original is much larger.
    static func thumbnail(_ data: Data, size: Int = 1400) throws -> CGImage {
        guard data.count <= imageLimit else { throw RecipeImportError.tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw RecipeImportError.unreadable
        }
        return image
    }

    static func cover(_ data: Data) async throws -> Data {
        let image = try thumbnail(data, size: 1050)
        guard let bytes = UIImage(cgImage: image).jpegData(compressionQuality: 0.82),
              bytes.count <= 1_500_000 else { throw RecipeImportError.tooLarge }
        return bytes
    }

    static func text(in data: Data) async throws -> String {
        let image = try thumbnail(data, size: 2048)
        return try recognizedText(in: image)
    }

    static func recognizedText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Preserve short unit words that a general dictionary can turn into
        // unrelated text. Never substitute one quantity or unit for another.
        request.customWords = ["tbsp", "tsp", "ml", "oz", "fl oz", "mg", "espresso", "matcha", "latte"]
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { throw RecipeImportError.unreadable }
        return lines.joined(separator: "\n")
    }

    static func readablePage(_ source: String) -> URL? {
        guard let value = RecipeReader.canonical(source), let url = URL(string: value),
              let host = url.host, !RecipeReader.isSocial(host),
              host.recipeContains(#"^(?:[a-z0-9-]+\.)+[a-z]{2,63}$"#),
              ![".local", ".internal", ".localhost", ".lan", ".home", ".arpa"].contains(where: host.hasSuffix)
        else { return nil }
        return url
    }

    private final class PageSession: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let url = request.url, readablePage(url.absoluteString) != nil,
                  url.host == task.originalRequest?.url?.host, task.countOfBytesReceived < 2_000_000 else {
                completionHandler(nil); return
            }
            completionHandler(request)
        }
    }

    static func recipes(at source: String, configuration: URLSessionConfiguration = .ephemeral) async throws -> [RecipeImport] {
        guard let url = readablePage(source) else { throw RecipeImportError.unsupported }
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration, delegate: PageSession(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              ["text/html", "application/xhtml+xml"].contains(http.mimeType ?? ""),
              http.expectedContentLength <= 2_000_000 else { throw RecipeImportError.unreadable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_000_000 else { throw RecipeImportError.tooLarge }
            data.append(byte)
        }
        try Task.checkCancellation()
        let recipes = RecipeReader.website(String(decoding: data, as: UTF8.self), source: source)
        guard !recipes.isEmpty else { throw RecipeImportError.unreadable }
        return recipes
    }
}
