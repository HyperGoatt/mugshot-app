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
                               } : [], slope: TextBox.slope(topLeft: observation.topLeft, topRight: observation.topRight,
                                                          bottomLeft: observation.bottomLeft, bottomRight: observation.bottomRight))
            }
            guard !boxes.isEmpty else { throw RecipeImportError.unreadable }
            let lines = alignedRows(boxes, image: image) { column in
                recheckColumn(column, in: image, words: request.customWords)
            }
            try Task.checkCancellation()
            return lines.joined(separator: "\n")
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
        var slope: CGFloat = 0

        static func slope(topLeft: CGPoint, topRight: CGPoint, bottomLeft: CGPoint, bottomRight: CGPoint) -> CGFloat {
            guard topRight.x > topLeft.x, bottomRight.x > bottomLeft.x else { return 0 }
            let top = (topRight.y - topLeft.y) / (topRight.x - topLeft.x)
            let bottom = (bottomRight.y - bottomLeft.y) / (bottomRight.x - bottomLeft.x)
            guard abs(top - bottom) <= 0.025 else { return 0 }
            return (top + bottom) / 2
        }
    }

    private enum DisputedDose {
        case missingNumber(String)
        case checkAmount
    }

    // An entire frame and a crop can disagree even at full confidence.
    // Read just the column once and return its boxes in frame coordinates.
    // Failure leaves the ordinary read intact. No crop leaves this call.
    private static func recheckColumn(_ column: [CGRect], in image: CGImage, words: [String]) -> [TextBox] {
        guard !Task.isCancelled, (3...32).contains(column.count) else { return [] }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let bounds = column.reduce(CGRect.null) { $0.union($1) }
        let margin = column.map(\.height).sorted()[column.count / 2] * height
        let focus = CGRect(x: bounds.minX * width, y: (1 - bounds.maxY) * height,
                           width: bounds.width * width, height: bounds.height * height)
        let region = focus.insetBy(dx: -2.5 * margin, dy: -1.25 * margin).integral
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !region.isEmpty, region.width * region.height <= min(1_200_000, width * height * 0.65),
              let crop = image.cropping(to: region) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        request.customWords = words
        do { try VNImageRequestHandler(cgImage: crop).perform([request]) }
        catch { return [] }
        guard let results = request.results, results.count <= 64 else { return [] }
        return results.compactMap { observation in
            guard let top = observation.topCandidates(1).first, top.string.utf8.count <= 40 else { return nil }
            let r = observation.boundingBox
            let box = CGRect(x: (region.minX + r.minX * region.width) / width,
                             y: 1 - (region.minY + (1 - r.minY) * region.height) / height,
                             width: r.width * region.width / width, height: r.height * region.height / height)
            return TextBox(text: top.string, box: box, confidence: top.confidence)
        }
    }

    /// A crop cannot add a new row, change units or supply a number.
    /// Only a conflicting dose at the same position can challenge an integer.
    private static func columnReadings(_ boxes: [TextBox], at indices: [Int], unit: String,
                                       recheck: (([CGRect]) -> [TextBox])?) -> [Int: String] {
        guard let recheck, (3...32).contains(indices.count) else { return [:] }
        let integers = indices.filter { boxes[$0].text.recipeContains(#"^[0-9]{1,4}\h*"# + unit + "$") }
        guard !integers.isEmpty else { return [:] }
        let column = recheck(indices.map { boxes[$0].box })
        var readings = [Int: String]()
        for index in integers {
            let row = boxes[index].box
            let same = column.filter {
                abs(row.midY - $0.box.midY) < 0.5 * min(row.height, $0.box.height) &&
                row.intersection($0.box).width > 0.5 * min(row.width, $0.box.width)
            }
            if same.count == 1, let other = same.first, other.confidence >= 0.5,
               other.text != boxes[index].text,
               other.text.recipeContains(#"[%％½¼¾⅓⅔⅛⅜⅝⅞]|[0-9]/[0-9]"#) ||
                other.text.recipeContains(#"^[0-9]{1,4}\h*"# + unit + "$") {
                readings[index] = other.text
            }
        }
        return readings
    }

    private static func disputedDose(_ dose: String, alternatives: [String], suffix: String, unit: String,
                                     fromColumn: Bool = false) -> DisputedDose? {
        guard !alternatives.isEmpty, dose.utf8.count <= 40 else { return nil }
        let glyph = "[½¼¾⅓⅔⅛⅜⅝⅞]"
        let pattern = #"^([\d/½¼¾⅓⅔⅛⅜⅝⅞ ]{1,12}?)\h*("# + unit + ")$"
        let top = dose.recipeGroups(pattern)
        guard top.count == 2 else { return nil }
        // A partial slash is consistent with a single fraction. For a
        // mixed number, the leading digit may itself belong to that
        // fraction. Keep the primary reading and ask for a check.
        let hasGlyph = top[0].recipeContains(glyph)
        var alternate: String?
        var pieces = [String]()
        var check = false
        let integer = Int(top[0])
        let sameUnit = NSRegularExpression.escapedPattern(for: top[1]) + "$"
        var dissent = 0
        for raw in alternatives.prefix(2) where raw.utf8.count <= 40 && raw != dose {
            let candidate = raw + suffix
            let other = candidate.recipeGroups(pattern)
            // With separate number and unit boxes, alternatives often
            // drop one digit at the edge or in the middle. Such fragments
            // alone cannot show a slash or a missing decimal point.
            let clipped = !suffix.isEmpty && integer != nil && raw.count + 1 == top[0].count &&
                top[0].indices.contains { top[0].replacingCharacters(in: $0...$0, with: "") == raw }
            // A percent sign next to the same unit changes the scale
            // or can be a misread fraction. Neither is a clear integer.
            if integer != nil, candidate.contains("%") || candidate.contains("％"),
               candidate.recipeContains(#"^[0-9]{1,4}\h*[%％]\h*"# + sameUnit) {
                check = true
            }
            if !clipped, let integer, let token = candidate.recipeGroups(#"^([0-9]{1,4}|[a-z])\h*"# + sameUnit).first,
               Int(token) != integer {
                dissent += 1
                // A separate crop can dispute an integer outright. In
                // the same pass, another multi-digit reading can signal
                // a collapsed mixed number. Ignore clipped alternatives.
                if Int(token) != nil, fromColumn || (token.count > 1 &&
                    !top[0].indices.contains { top[0].replacingCharacters(in: $0...$0, with: "") == token }) {
                    check = true
                }
            }
            guard other.count == 2, other[1].ingredientKey == top[1].ingredientKey else { continue }
            let partial = other[0].recipeContains(#"^(?:/[0-9]*|[0-9]+/)$"#)
            if hasGlyph && !other[0].recipeContains(glyph) {
                if partial, alternatives.count >= 2, top[0].recipeContains(#"^[0-9]"#) { check = true }
                continue
            }
            if partial { return .missingNumber(top[1]) }
            // Ignore mere formatting. Hold an integer when a fraction
            // is plausible, or when both other readings show the same
            // competing amount. Neither can determine the replacement.
            let fractional = top[0].recipeContains(#"^[0-9]+$"#) &&
                other[0].recipeContains(#"^(?:[0-9]+/[0-9]+|[0-9]*\h*"# + glyph + ")$")
            if other[0] != top[0], fractional || hasGlyph || alternate == other[0],
               let first = RecipePortion.parse(top[0] + " ml item").amount,
               let next = RecipePortion.parse(other[0] + " ml item").amount, first != next {
                // A lone competing glyph can be an OCR error itself.
                // Retain the primary fraction for explicit review.
                if fractional || alternate == other[0] { return .missingNumber(top[1]) }
                check = true
            }
            if !clipped, !hasGlyph, other[0] != top[0], other[0].recipeContains(#"^[0-9]{1,4}(?: [0-9]{1,4})?$"#) {
                pieces.append(other[0])
            }
            alternate = other[0]
        }
        // A missing separator can join two printed numbers. Require
        // both other readings to describe the same break in the digits.
        if pieces.count == 2, top[0].recipeContains(#"^[1-9][0-9]{1,3}$"#) {
            for split in top[0].indices.dropFirst() {
                let left = String(top[0][..<split]), right = String(top[0][split...])
                let divided = left + " " + right
                if Set(pieces).isSubset(of: [left, right, divided]) { return .missingNumber(top[1]) }
            }
        }
        // No agreement on the number, even though all three read the
        // same unit. Don't guess which of the readings is correct.
        if dissent == 2 { return .missingNumber(top[1]) }
        return check ? .checkAmount : nil
    }

    /// Vision can quantize short words to horizontal rectangles. Require
    /// multiple longer, tilted edges to agree in pixel space before using
    /// that angle for a second pass. Do not estimate it from row offsets.
    private static func projectedRows(_ boxes: [TextBox], aspect: CGFloat) -> [CGRect]? {
        let slopes = boxes.compactMap { item -> CGFloat? in
            let value = item.slope / aspect
            guard item.confidence >= 0.5, item.box.width * aspect >= 1.75 * item.box.height,
                  abs(value) > 0.035, abs(value) < 0.25 else { return nil }
            return value
        }.sorted()
        guard slopes.count >= 3 else { return nil }
        func middle(_ values: [CGFloat]) -> CGFloat {
            (values[(values.count - 1) / 2] + values[values.count / 2]) / 2
        }
        let center = middle(slopes)
        let stable = slopes.filter { abs($0 - center) <= 0.025 }
        guard abs(center) >= 0.05, stable.count >= 3, stable.count * 2 > slopes.count,
              slopes.allSatisfy({ $0.sign == center.sign }) else { return nil }
        let slope = middle(stable)
        // Shift centers onto common axes. Keep the original height test
        // and the unmodified image boxes for every pixel or crop check.
        return boxes.map {
            $0.box.offsetBy(dx: slope * ($0.box.midY - 0.5) / aspect,
                            dy: -slope * ($0.box.midX - 0.5) * aspect)
        }
    }

    /// Vision sometimes returns a whole column before the next one.
    /// Pair only repeated, aligned ingredient and measure columns in
    /// this image. Preserve reading order everywhere else.
    static func alignedRows(_ boxes: [TextBox], image: CGImage? = nil,
                            recheck: (([CGRect]) -> [TextBox])? = nil) -> [String] {
        let ordinary = matchedRows(boxes, image: image, projected: nil, recheck: recheck)
        guard (6...128).contains(boxes.count), let image, !Task.isCancelled,
              let projected = projectedRows(boxes, aspect: CGFloat(image.width) / CGFloat(image.height)) else { return ordinary }
        let original = boxes.map(\.text)
        if ordinary != original {
            // A middle column can look horizontal beside a tilted measure.
            // Never pick between two label columns repeated on these rows.
            let crowded = boxes.indices.filter { index in
                let text = boxes[index].text
                guard text.first?.isNumber == true, text.contains(where: { $0.isLetter }) else { return false }
                let labels = boxes.indices.filter { other in
                    boxes[other].text.first?.isLetter == true &&
                    abs(projected[index].midY - projected[other].midY) < 0.55 * min(projected[index].height, projected[other].height)
                }
                return labels.count > 1
            }
            return crowded.count >= 2 ? original : ordinary
        }
        return matchedRows(boxes, image: image, projected: projected, recheck: recheck)
    }

    private static func matchedRows(_ boxes: [TextBox], image: CGImage?, projected: [CGRect]?,
                                    recheck: (([CGRect]) -> [TextBox])?) -> [String] {
        let original = boxes.map(\.text)
        guard (4...128).contains(boxes.count) else { return original }
        func layout(_ index: Int) -> CGRect { projected?[index] ?? boxes[index].box }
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
                let delta = abs(layout(index).midY - layout(other).midY)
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
            Set(units).count != units.count || !aligned(units.map(layout))) {
            pairs.removeAll { $0.suffix != nil }
        }
        guard pairs.filter({ unclearUnits[$0.amount] == nil }).count >= 2,
              Set(pairs.map(\.label)).count == pairs.count, let first = pairs.first else { return original }
        let leading = boxes[first.amount].box.midX < boxes[first.label].box.midX
        guard pairs.allSatisfy({ (boxes[$0.amount].box.midX < boxes[$0.label].box.midX) == leading }),
              aligned(pairs.map { layout($0.amount) }),
              aligned(pairs.map { layout($0.label) }) else { return original }
        if projected != nil {
            // A tilted table can only produce a review draft. All measured
            // rows must participate. Keep consecutive reading order intact.
            guard pairs.count >= 3, unclearUnits.isEmpty, pairs.count == amounts.count,
                  pairs.contains(where: { abs($0.amount - $0.label) > 1 }) else { return original }
            // An unpaired line inside the table or several unmatched
            // lines beyond either end may hide gaps or adjacent columns.
            let used = Set(amounts + units + pairs.map { $0.label })
            let table = used.reduce(CGRect.null) { $0.union(layout($1)) }
            let other = boxes.indices.filter { !used.contains($0) }.map(layout)
            guard other.allSatisfy({ $0.minY > table.maxY || $0.maxY < table.minY }),
                  other.filter({ $0.minY > table.maxY }).count <= 1,
                  other.filter({ $0.maxY < table.minY }).count <= 1 else { return original }
        }
        let readings = units.isEmpty ? columnReadings(boxes, at: pairs.map(\.amount), unit: unit, recheck: recheck) : [:]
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
            } else {
                var primary = disputedDose(dose, alternatives: boxes[pair.amount].alternatives, suffix: suffix, unit: unit)
                let secondary = readings[pair.amount].flatMap {
                    disputedDose(dose, alternatives: [$0], suffix: suffix, unit: unit, fromColumn: true)
                }
                if projected != nil, primary == nil { primary = .checkAmount }
                if primary == nil, secondary == nil, let image, pairs.count <= 32, dose.utf8.count <= 40,
                   let digits = dose.recipeGroups(#"^([0-9]{1,4})\h*"# + unit + "$").first,
                   FractionInk.present(in: image, box: boxes[pair.amount].box, digits: digits.count) {
                    primary = .checkAmount
                }
                // A weaker warning must never restore a withheld number.
                switch (primary, secondary) {
                case (.missingNumber(let clearUnit), _), (_, .missingNumber(let clearUnit)):
                    lines[output] = pair.name + " | ? " + clearUnit
                case (.checkAmount, _), (_, .checkAmount):
                    lines[output] = pair.name + " | " + dose + " ?"
                case (nil, nil):
                    lines[output] = SocialRecipeDrafts.mayBeMixedFraction(dose)
                        ? pair.name + " | " + dose : dose + " " + pair.name
                }
            }
            lines[max(pair.label, pair.amount)] = ""
        }
        return lines.filter { !$0.isEmpty }
    }

    /// A small diagonal with two offset figures can survive in the image
    /// after both text readings have dropped a fraction. This check is
    /// local to a measured row and can only request review.
    private enum FractionInk {
        static func present(in image: CGImage, box: CGRect, digits: Int) -> Bool {
            guard (1...4).contains(digits), !Task.isCancelled, !box.isEmpty,
                  CGRect(x: 0, y: 0, width: 1, height: 1).contains(box) else { return false }
            let w = CGFloat(image.width), h = CGFloat(image.height)
            let line = CGRect(x: box.minX * w, y: (1 - box.maxY) * h, width: box.width * w, height: box.height * h)
            guard line.width >= 5, line.height >= 6, line.height < line.width * 2.5 else { return false }
            let pad = 0.24 * line.height
            let rect = line.insetBy(dx: -pad, dy: -pad).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
            let scale = min(1, 60 / line.height, 520 / rect.width)
            let width = Int((rect.width * scale).rounded()), height = Int((rect.height * scale).rounded())
            let em = Double(line.height * scale)
            guard width >= 6, em >= 7, width * height < 60_000, let crop = image.cropping(to: rect) else { return false }
            var pixels = [UInt8](repeating: 0, count: width * height)
            guard pixels.withUnsafeMutableBytes({ bytes in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.interpolationQuality = .medium
                context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }) else { return false }

            // Estimate the background from the border. Use the opposite
            // end of the histogram for ink, ignoring a few extreme pixels.
            var histogram = [Int](repeating: 0, count: 256), border = histogram
            for (i, value) in pixels.enumerated() {
                histogram[Int(value)] += 1
                if i < width || i >= pixels.count - width || i % width == 0 || i % width == width - 1 {
                    border[Int(value)] += 1
                }
            }
            func tone(_ counts: [Int], _ quantile: Double) -> Double {
                var left = Int(Double(counts.reduce(0, +)) * quantile)
                for (i, count) in counts.enumerated() {
                    left -= count
                    if left < 0 { return Double(i) }
                }
                return 255
            }
            let paper = tone(border, 0.5), low = tone(histogram, 0.035), high = tone(histogram, 0.965)
            let contrast = (paper - low > high - paper ? low : high) - paper
            guard abs(contrast) >= 40 else { return false }
            func matches(_ level: Double) -> Bool {
                let threshold = paper + level * contrast
                let mask = pixels.map { contrast > 0 ? Double($0) > threshold : Double($0) < threshold }
                let marks = components(mask, width: width, minimum: max(2, Int(0.0025 * em * em)))
                return fraction(in: marks, line: em, start: Double((line.minX - rect.minX) * scale), digits: digits)
            }
            // Require a stable shape at two thresholds. Thin type and
            // shadows can fragment ordinary digits at a single threshold.
            let first = matches(0.5), second = matches(0.4)
            return first == second ? first : matches(0.7)
        }

        private static func components(_ mask: [Bool], width: Int, minimum: Int) -> [Mark] {
            var pending = mask, stack = [Int](), marks = [Mark]()
            let height = mask.count / width
            for i in pending.indices where pending[i] {
                var mark = Mark()
                stack.append(i)
                pending[i] = false
                while let index = stack.popLast() {
                    let x = index % width, y = index / width
                    mark.add(x, y)
                    for row in max(0, y - 1)...min(y + 1, height - 1) {
                        for column in max(0, x - 1)...min(x + 1, width - 1) {
                            let next = row * width + column
                            if pending[next] {
                                stack.append(next)
                                pending[next] = false
                            }
                        }
                    }
                }
                if mark.count >= minimum { marks.append(mark) }
                if marks.count > 36 { return [] }
            }
            return marks
        }

        // Connected ink only. Pixel moments give the component's
        // principal direction and width without a template or a font.
        private struct Mark {
            var left = Int.max, top = Int.max, right = 0, bottom = 0, count = 0
            var sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0
            var width: Double { Double(right - left + 1) }
            var height: Double { Double(bottom - top + 1) }
            var x: Double { sx / Double(count) }
            var y: Double { sy / Double(count) }
            mutating func add(_ x: Int, _ y: Int) {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                count += 1
                sx += Double(x)
                sy += Double(y)
                sxx += Double(x * x)
                syy += Double(y * y)
                sxy += Double(x * y)
            }
            var axes: (rise: Double, run: Double, length: Double, spread: Double) {
                let xx = sxx / Double(count) - x * x, yy = syy / Double(count) - y * y
                let xy = sxy / Double(count) - x * y
                let angle = atan2(-2 * xy, xx - yy) / 2
                let span = hypot(xx - yy, 2 * xy)
                let length = sqrt(max(0, 6 * (xx + yy + span)))
                let thickness = sqrt(max(0, 6 * (xx + yy - span)))
                return (sin(angle), cos(angle), length, thickness / max(1, length))
            }
        }

        private static func fraction(in marks: [Mark], line: Double, start: Double, digits: Int) -> Bool {
            guard marks.count >= 3 else { return false }
            for bar in marks where bar.width >= 3 && bar.height >= 3 {
                let axis = bar.axes
                guard axis.rise > 0.16, axis.run > 0.18, axis.spread <= 1 / 3.6,
                      axis.length >= max(5, 0.25 * line), axis.length <= 1.68 * line else { continue }
                // One small figure on either side of the same rising slash.
                func beside(_ mark: Mark, _ side: Double) -> Bool {
                    let dx = side * (mark.x - bar.x), dy = side * (mark.y - bar.y)
                    let distance = axis.rise * dx + axis.run * dy
                    return distance >= max(1.3, axis.spread * axis.length) && distance <= axis.length &&
                        dy > 0 && dx >= -bar.height / 8 && mark.height >= 3 && mark.count >= 4 &&
                        mark.height < line * 0.98 && mark.width < line * 0.88
                }
                let uppers = marks.filter { beside($0, -1) }
                guard !uppers.isEmpty else { continue }
                for lower in marks where beside(lower, 1) {
                    for upper in uppers {
                        let size = Double(max(lower.bottom, bar.bottom) - min(upper.top, bar.top) + 1)
                        let dy = (lower.y - upper.y) / size, dx = (lower.x - upper.x) / size
                        // Measure the figures relative to the whole cluster.
                        // Exclude adjacent full-height letters, isolated
                        // hairlines and shapes outside the number.
                        guard size >= 6, (0.44...1.4).contains(size / line),
                              (0.23...0.8).contains(upper.height / size), (0.23...0.8).contains(lower.height / size),
                              (0.5...2).contains(upper.height / lower.height),
                              min(lower.width, upper.width) > 0.05 * size, max(lower.width, upper.width) < 0.8 * size,
                              (0.22...0.8).contains(dy), (0.02...1.3).contains(dx), dx + dy > 0.4,
                              (0.4...1.65).contains(axis.length / size),
                              abs((upper.y + lower.y) * 0.5 - bar.y) < 0.2 * size,
                              abs((upper.x + lower.x) * 0.5 - bar.x) < 0.28 * size,
                              bar.x <= start + size * (Double(digits) + 1.2),
                              max(upper.axes.spread, lower.axes.spread) >= 1 / 3,
                              min(lower.count, upper.count) * 4 >= max(lower.count, upper.count)
                        else { continue }
                        let trio = [upper, lower, bar]
                        let x0 = min(upper.left, lower.left, bar.left), x1 = max(upper.right, lower.right, bar.right)
                        let y0 = min(upper.top, lower.top, bar.top), y1 = max(upper.bottom, lower.bottom, bar.bottom)
                        guard Double(x1 - x0 + 1) <= 1.6 * size else { continue }
                        let clutter = marks.contains { mark in
                            mark.count >= max(3, min(upper.count, lower.count) / 4) &&
                            !trio.contains { $0.x == mark.x && $0.y == mark.y } &&
                            mark.x >= Double(x0) && mark.x <= Double(x1) && mark.y >= Double(y0) && mark.y <= Double(y1)
                        }
                        if !clutter, marks.filter({ $0.x < upper.x && $0.height >= 0.6 * size }).count <= digits {
                            return true
                        }
                    }
                }
            }
            return false
        }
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
