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
            let observations = request.results ?? []
            let limit = (4...128).contains(observations.count) ? 3 : 1
            let boxes = observations.compactMap { observation -> TextBox? in
                let readings = observation.topCandidates(limit)
                guard let text = readings.first else { return nil }
                let numeric = text.string.utf8.count <= 40 && text.string.first?.isNumber == true
                return TextBox(text: text.string, box: observation.boundingBox, confidence: text.confidence,
                               alternatives: numeric ? readings.dropFirst().compactMap {
                                   $0.string.utf8.count <= 40 ? $0.string : nil
                               } : [])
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
        // The alternatives live for this image only. A different reading
        // may challenge a quantity but never supplies one.
        var alternatives: [String] = []
    }

    private static func disputedFraction(_ dose: String, alternatives: [String], suffix: String, unit: String) -> String? {
        guard !alternatives.isEmpty, dose.utf8.count <= 40 else { return nil }
        let glyph = "[½¼¾⅓⅔⅛⅜⅝⅞]"
        let pattern = #"^([\d/½¼¾⅓⅔⅛⅜⅝⅞ ]{1,12}?)\h*("# + unit + ")$"
        let top = dose.recipeGroups(pattern)
        guard top.count == 2 else { return nil }
        // A partially read slash is consistent with a visible fraction
        // glyph. Require a competing glyph to challenge that reading.
        let hasGlyph = top[0].recipeContains(glyph)
        var alternate: String?
        for raw in alternatives.prefix(2) where raw.utf8.count <= 40 && raw != dose {
            let other = (raw + suffix).recipeGroups(pattern)
            guard other.count == 2, other[1].ingredientKey == top[1].ingredientKey else { continue }
            if hasGlyph && !other[0].recipeContains(glyph) { continue }
            if other[0].recipeContains(#"^(?:/[0-9]*|[0-9]+/)$"#) { return top[1] }
            // Ignore mere formatting. Hold an integer when a fraction
            // is plausible, or when both other readings show the same
            // competing amount. Neither can determine the replacement.
            let fractional = top[0].recipeContains(#"^[0-9]+$"#) &&
                other[0].recipeContains(#"^(?:[0-9]+/[0-9]+|[0-9]*"# + glyph + ")$")
            if other[0] != top[0], fractional || alternate == other[0],
               let first = RecipePortion.parse(top[0] + " ml item").amount,
               let next = RecipePortion.parse(other[0] + " ml item").amount, first != next { return top[1] }
            alternate = other[0]
        }
        return nil
    }

    /// Vision sometimes returns a whole column before the next one.
    /// Pair only repeated, aligned ingredient and measure columns in
    /// this image. Preserve reading order everywhere else.
    static func alignedRows(_ boxes: [TextBox]) -> [String] {
        let original = boxes.map(\.text)
        guard (4...128).contains(boxes.count) else { return original }
        let number = #"(?:\d{1,4}(?:[.,]\d{1,3})?|(?:\d{1,4}\h+)?\d{1,4}/[1-9]\d{0,2}|\d?\h*[½¼¾⅓⅔⅛⅜⅝⅞])"#
        let unit = #"(?:fl\.?\h*oz|oz|ml|g|cups?|tsp|tbsp|shots?|dash(?:es)?|pinch(?:es)?|drops?|scoops?|pumps?|"# +
            #"grams?|ounces?|teaspoons?|tablespoons?|millilit(?:er|re)s?|lit(?:er|re)s?|slices?|sprigs?|sticks?|parts?|cubes?|bags?|pods?)\.?"#
        let measure = "^" + number + #"\h*"# + unit + "$"
        let separate = boxes.indices.filter { boxes[$0].text.recipeContains("^" + number + "$") }
        let international = SocialMeasuredRecipe.localizedVisualAmounts(in: original)
        let amounts = boxes.indices.filter { international.contains($0) || boxes[$0].text.recipeContains(measure) } + separate
        guard amounts.count >= 2 else { return original }
        // Nutrition panels and size charts also align names and amounts.
        let nutrient = #"^(?:energy|saturated fat|unsaturated fat|total fat|trans fat|protein|carbohydrates?|total carbohydrates?|"# +
            #"sodium|cholesterol|total sugars|dietary (?:fiber|fibre))\h*:?$"#
        let table = #"^(?:nutrition(?: facts| information)?|supplement facts|daily value|serving size|menu|sizes?(?: (?:and|&) prices)?)\h*:?$"#
        guard !original.contains(where: { $0.recipeContains(table) }),
              original.filter({ $0.recipeContains(nutrient) }).count < 2 else { return original }
        // A detached unit with no recognized number makes the column
        // incomplete. Do not present the remaining rows as a full list.
        let detachedUnits = separate.isEmpty ? Set<Int>() : Set(boxes.indices.filter {
            boxes[$0].text.recipeContains("^" + unit + "$")
        })
        // A digit inside a unit can break a list at a perfectly readable
        // amount. Require a second reading of that same number with a
        // complete measure, but never copy the suggested unit.
        var unclearUnits = [Int: String]()
        for index in boxes.indices where !boxes[index].alternatives.isEmpty {
            let text = boxes[index].text
            guard text.utf8.count <= 40,
                  let amount = text.recipeGroups(#"^([0-9]{1,4})\h+(?:[a-z]*[0-9]+[a-z]+|[a-z]+[0-9]+)$"#).first,
                  boxes[index].alternatives.prefix(2).contains(where: {
                      $0.utf8.count <= 40 && $0.recipeContains("^" + amount + #"\h*"# + unit + "$")
                  }) else { continue }
            unclearUnits[index] = amount
        }
        var pairs: [(amount: Int, label: Int, name: String, suffix: Int?)] = []
        for index in amounts + unclearUnits.keys.sorted() {
            let amount = boxes[index]
            guard amount.confidence >= 0.5 else { continue }
            var row = boxes.indices.filter { other in
                let delta = abs(amount.box.midY - boxes[other].box.midY)
                return other != index && delta < 0.55 * min(amount.box.height, boxes[other].box.height)
            }
            // Some layouts put the number and unit in separate columns.
            // Consume both only on an unambiguous row, in reading order.
            var suffix: Int?
            if separate.contains(index) {
                let units = row.filter { detachedUnits.contains($0) }
                guard row.count == 2, units.count == 1, let i = units.first,
                      boxes[i].confidence >= 0.5, amount.box.maxX < boxes[i].box.minX,
                      boxes[i].box.minX - amount.box.maxX < 0.14 else { continue }
                suffix = i
                row.removeAll { $0 == i }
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
                  name.box.maxX < amount.box.minX || boxes[suffix ?? index].box.maxX < name.box.minX,
                  labelText.recipeContains(#"^\p{L}[\p{L}\p{M} '’-]{1,52}$"#),
                  !labelText.recipeContains(#"\b(?:menu|price|order|buy|shop|sale|free|sponsored|follow|off|small|medium|large|step|calories|nutrition|servings?)\b"#),
                  !labelText.recipeContains(#"^(?:mini|petite|regular|standard|tall|extra large|jumbo|family|single|double|triple|size|volume|net|total|weight|serves?|yields?|ingredients?|method|directions?|address|location)$"#),
                  !SocialRecipeDrafts.isInstruction(labelText) else { continue }
            pairs.append((index, label, labelText, suffix))
        }
        // A single colon may belong to a section heading.
        if pairs.filter({ boxes[$0.label].text.hasSuffix(":") }).count == 1 {
            pairs.removeAll { boxes[$0.label].text.hasSuffix(":") }
        }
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
        let units = pairs.compactMap(\.suffix)
        if !units.isEmpty && (units.count < 2 || units.count != separate.count || units.count != detachedUnits.count ||
            Set(units).count != units.count || !aligned(units.map { boxes[$0].box })) {
            pairs.removeAll { $0.suffix != nil }
        }
        guard pairs.filter({ unclearUnits[$0.amount] == nil }).count >= 2,
              Set(pairs.map(\.label)).count == pairs.count, let first = pairs.first else { return original }
        let leading = boxes[first.amount].box.midX < boxes[first.label].box.midX
        guard pairs.allSatisfy({ (boxes[$0.amount].box.midX < boxes[$0.label].box.midX) == leading }),
              aligned(pairs.map { boxes[$0.amount].box }),
              aligned(pairs.map { boxes[$0.label].box }) else { return original }
        var lines = original
        for pair in pairs {
            // Preserve both fields of an uncertain dose as a raw row for
            // review. A detached amount may otherwise end up in the method.
            var dose = original[pair.amount]
            if let unit = pair.suffix {
                dose += " " + original[unit]
                lines[unit] = ""
            }
            let output = min(pair.label, pair.amount)
            let suffix = pair.suffix.map { " " + original[$0] } ?? ""
            if let amount = unclearUnits[pair.amount] {
                lines[output] = pair.name + " | " + amount + " ?"
            } else if let clearUnit = disputedFraction(dose, alternatives: boxes[pair.amount].alternatives,
                                                      suffix: suffix, unit: unit) {
                lines[output] = pair.name + " | ? " + clearUnit
            } else {
                lines[output] = SocialRecipeDrafts.mayBeMixedFraction(dose)
                    ? pair.name + " | " + dose : dose + " " + pair.name
            }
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
