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

    static func recognizedText(in image: CGImage, detectLanguage: Bool = false) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = detectLanguage
        request.usesLanguageCorrection = true
        // Preserve short unit words that a general dictionary can turn into
        // unrelated text. Never substitute one quantity or unit for another.
        request.customWords = ["tbsp", "tsp", "ml", "oz", "fl oz", "mg", "espresso", "matcha", "latte"]
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        #if DEBUG
        if detectLanguage {
            let boxes = (request.results ?? []).compactMap { observation -> TextBox? in
                guard let text = observation.topCandidates(1).first else { return nil }
                return TextBox(text: text.string, box: observation.boundingBox, confidence: text.confidence)
            }
            guard !boxes.isEmpty else { throw RecipeImportError.unreadable }
            return alignedRows(boxes).joined(separator: "\n")
        }
        #endif
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { throw RecipeImportError.unreadable }
        return lines.joined(separator: "\n")
    }

    #if DEBUG
    struct TextBox {
        let text: String
        let box: CGRect
        var confidence: Float = 1
    }

    // Vision sometimes drops the space in a mixed fraction. Only hold
    // a multi-digit improper fraction if splitting its numerator could
    // yield a whole number and a nonzero proper fraction.
    private static func mayBeMixedFraction(_ dose: String) -> Bool {
        guard dose.contains("/") else { return false }
        let parts = dose.recipeGroups(#"^(\d{2,4})/(\d{1,3})"#)
        guard parts.count == 2, let numerator = Int(parts[0]),
              let denominator = Int(parts[1]), numerator > denominator else { return false }
        return parts[0].indices.dropFirst().contains { index in
            guard let remainder = Int(parts[0][index...]) else { return false }
            return remainder > 0 && remainder < denominator
        }
    }

    /// Vision sometimes returns a whole column before the next one.
    /// Pair only repeated, aligned ingredient and measure columns in
    /// this image. Preserve reading order everywhere else.
    static func alignedRows(_ boxes: [TextBox]) -> [String] {
        let original = boxes.map(\.text)
        guard (4...128).contains(boxes.count) else { return original }
        let number = #"(?:\d{1,4}(?:[.,]\d{1,3})?|(?:\d{1,4}\h+)?\d{1,4}/[1-9]\d{0,2}|\d?\h*[½¼¾⅓⅔⅛⅜⅝⅞])"#
        let measure = "^" + number + #"\h*(?:fl\.? oz|oz|ml|g|cups?|tsp|tbsp|shots?|dash(?:es)?|pinch(?:es)?|drops?|scoops?|pumps?|grams?|ounces?|teaspoons?|tablespoons?)\.?$"#
        let amounts = boxes.indices.filter { boxes[$0].text.recipeContains(measure) }
        guard amounts.count >= 2 else { return original }
        var pairs: [(amount: Int, label: Int, name: String)] = []
        for index in amounts {
            let amount = boxes[index]
            guard amount.confidence >= 0.5 else { continue }
            let row = boxes.indices.filter { other in
                let delta = abs(amount.box.midY - boxes[other].box.midY)
                return other != index && delta < 0.55 * min(amount.box.height, boxes[other].box.height)
            }
            guard row.count == 1, let label = row.first else { continue }
            let name = boxes[label]
            let colon = name.text.hasSuffix(":")
            let labelText = colon ? String(name.text.dropLast()).recipeTrim : name.text
            if colon {
                guard name.box.maxX < amount.box.minX,
                      !labelText.recipeContains(#"\b(?:steps?|ingredients?|directions|instructions|method|serves?|makes?|yields?|servings?|calories|size|total|nutrition|recipe|weight|volume|net|per|cafe|address|location)\b"#)
                else { continue }
            }
            guard name.confidence >= 0.5,
                  name.box.maxX < amount.box.minX || amount.box.maxX < name.box.minX,
                  labelText.recipeContains(#"^\p{L}[\p{L}\p{M} '’-]{1,52}$"#),
                  !labelText.recipeContains(#"\b(?:menu|price|order|buy|shop|sale|free|sponsored|follow|off|small|medium|large|step)\b"#),
                  !SocialRecipeDrafts.isInstruction(labelText) else { continue }
            pairs.append((index, label, labelText))
        }
        // A single colon may belong to a section heading.
        if pairs.filter({ boxes[$0.label].text.hasSuffix(":") }).count == 1 {
            pairs.removeAll { boxes[$0.label].text.hasSuffix(":") }
        }
        guard pairs.count >= 2, Set(pairs.map(\.label)).count == pairs.count, let first = pairs.first else { return original }
        let leading = boxes[first.amount].box.midX < boxes[first.label].box.midX
        // The same edge has to line up across the whole column. An
        // unrelated subtitle opposite a quantity is not an ingredient.
        func aligned(_ column: [CGRect]) -> Bool {
            func close(_ edge: KeyPath<CGRect, CGFloat>) -> Bool {
                let values = column.map { $0[keyPath: edge] }
                guard let lo = values.min(), let hi = values.max() else { return false }
                return hi - lo < 0.07
            }
            return close(\.minX) || close(\.maxX) || close(\.midX)
        }
        guard pairs.allSatisfy({ (boxes[$0.amount].box.midX < boxes[$0.label].box.midX) == leading }),
              aligned(pairs.map { boxes[$0.amount].box }),
              aligned(pairs.map { boxes[$0.label].box }) else { return original }
        var lines = original
        for pair in pairs {
            // Preserve both fields of an uncertain dose as a raw row for
            // review. A detached amount may otherwise end up in the method.
            let dose = original[pair.amount]
            lines[min(pair.label, pair.amount)] = mayBeMixedFraction(dose)
                ? pair.name + " | " + dose : dose + " " + pair.name
            lines[max(pair.label, pair.amount)] = ""
        }
        return lines.filter { !$0.isEmpty }
    }
    #endif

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
