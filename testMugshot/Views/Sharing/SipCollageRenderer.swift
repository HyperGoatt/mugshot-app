import CoreImage
import SwiftUI
import UIKit

enum SipCollageStyle: String, CaseIterable, Identifiable {
    case receipt, prints, edge
    var id: String { rawValue }
}

enum SipCollageFormat: String, CaseIterable, Identifiable {
    case story, post
    var id: String { rawValue }

    var pixelSize: CGSize {
        switch self {
        case .story: return MugshotShareFormat.story.pixelSize
        case .post: return MugshotShareFormat.post.pixelSize
        }
    }
}

struct SipCollageCrop: Equatable {
    /// Normalized offset within the excess width and height of the filled frame.
    var x: CGFloat = 0.5
    var y: CGFloat = 0.5
    var zoom: CGFloat = 1

    func imageRect(size: CGSize, in frame: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return frame }
        let fill = max(frame.width / size.width, frame.height / size.height)
        let scale = fill * min(3, max(1, zoom))
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: frame.minX - (width - frame.width) * min(1, max(0, x)),
                      y: frame.minY - (height - frame.height) * min(1, max(0, y)),
                      width: width, height: height)
    }
}

/// The export boundary deliberately has no caption, notes, account, links, tags or coordinates.
struct SipCollageItem {
    let image: UIImage?
    let drink: String
    let cafe: String
    let sipRating: Double?
    let cafeRating: Double?
    var crop: SipCollageCrop = .init()
}

enum SipCollageRenderer {
    static func render(
        items: [SipCollageItem],
        style: SipCollageStyle = .receipt,
        format: SipCollageFormat = .story,
        sticker: Bool = true,
        group: Bool = false,
        width: CGFloat = 1080
    ) -> UIImage {
        let isGroup = group && (2...4).contains(items.count)
        let size = (isGroup ? SipCollageFormat.story : format).pixelSize
        let scale = min(1080, max(1, width.rounded())) / size.width
        let output = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let renderer = UIGraphicsImageRenderer(size: output, format: bitmapFormat())
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: output.width / size.width, y: output.height / size.height)
            cg.interpolationQuality = .high
            let canvas = Canvas(cg: cg, size: size, scale: scale)
            canvas.fill(canvas.bounds, .white)
            guard let primary = items.first, items.count <= 10 else { return }
            if isGroup {
                canvas.roundup(items)
            } else {
                let layout = Layout(count: items.count, style: primary.image == nil ? .receipt : style,
                                    format: format, primary: primary)
                canvas.draw(items, layout: layout, sticker: sticker)
            }
        }
    }

    /// Hit regions use the same 1080-pixel coordinate space as the renderer.
    static func frames(items: [SipCollageItem], style: SipCollageStyle, format: SipCollageFormat) -> [CGRect] {
        guard let primary = items.first, items.count <= 10 else { return [] }
        return Layout(count: items.count, style: primary.image == nil ? .receipt : style,
                      format: format, primary: primary).frames
    }

    static func frames(count: Int, style: SipCollageStyle, format: SipCollageFormat) -> [CGRect] {
        guard (1...10).contains(count) else { return [] }
        return Layout(count: count, style: style, format: format, primary: nil).frames
    }

    private static func bitmapFormat(opaque: Bool = true) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = opaque
        format.scale = 1
        format.preferredRange = .standard
        return format
    }
}

// MARK: - Shared export and editor geometry

private extension SipCollageRenderer {
    struct Layout {
        let count: Int
        let style: SipCollageStyle
        let post: Bool
        let wrap: TitleBreak?

        init(count: Int, style: SipCollageStyle, format: SipCollageFormat, primary: SipCollageItem?) {
            self.count = count
            self.style = style
            post = format == .post
            wrap = style == .receipt ? primary.flatMap(TitleBreak.init) : nil
        }

        var receiptBottom: CGFloat { (post ? 1045 : 1361) - (wrap == nil ? 0 : 66) }
        var printsBottom: CGFloat { post ? 988 : 1302 }
        var edgeTop: CGFloat {
            let heights: [CGFloat] = post
                ? [0, 0, 545, 568, 568, 496, 496, 480, 480, 480, 454]
                : [0, 0, 920, 940, 1000, 854, 840, 840, 835, 824, 790]
            return heights[count]
        }

        var printCard: CGRect {
            let height: CGFloat = post ? 410 : 506
            return CGRect(x: 541.5, y: post ? 284 : 445, width: 441, height: height - 12)
        }

        var frames: [CGRect] {
            let full = CGRect(x: 0, y: 0, width: 1080, height: post ? 1350 : 1920)
            switch style {
            case .receipt:
                let top: CGFloat = post ? 213 : 434
                return album(in: CGRect(x: post ? 42 : 86, y: top, width: post ? 996 : 908,
                                        height: receiptBottom - top), gap: 15)
            case .prints where count >= 3:
                let top: CGFloat = post ? 273 : 500
                return album(in: CGRect(x: 86, y: top, width: 908, height: printsBottom - top), gap: 32)
            case .prints where count == 2:
                let card = printCard
                return [full, CGRect(x: card.minX + 15, y: card.minY + 15,
                                     width: card.width - 30, height: card.height - 49.5)]
            case .prints where count == 1, .edge where count == 1:
                return [full]
            case .edge, .prints:
                let top = edgeTop
                let half = (top / 2).rounded()
                let lead = count > 4
                    ? [CGRect(x: 0, y: 0, width: 726, height: top),
                       CGRect(x: 738, y: 0, width: 342, height: half - 6),
                       CGRect(x: 738, y: half + 6, width: 342, height: top - half - 6)]
                    : [CGRect(x: 0, y: 0, width: 1080, height: top)]
                let y = top + (post ? 370 : 400)
                let area = CGRect(x: 0, y: y, width: 1080, height: full.height - y)
                return lead + mosaic(count - lead.count, in: area, gap: 12)
            }
        }

        private func album(in box: CGRect, gap: CGFloat) -> [CGRect] {
            if count == 1 { return [box] }
            if count == 2 { return split(box, gap: gap, rightCount: 1, fraction: 0.56) }
            let rightCount = count == 4 || count == 8 ? 1 : 2
            let remaining = count - 1 - rightCount
            let ratio: CGFloat
            switch count {
            case 1...6: ratio = 0.625
            case 7: ratio = 0.68
            case 8: ratio = 0.46
            default: ratio = 0.49
            }
            let height = remaining == 0 ? box.height : ((box.height - gap) * ratio).rounded()
            var top = box
            top.size.height = height
            let lead = split(top, gap: gap, rightCount: rightCount, fraction: rightCount == 1 ? 0.565 : 0.657)
            guard remaining > 0 else { return lead }
            let lower = CGRect(x: box.minX, y: top.maxY + gap, width: box.width, height: box.height - height - gap)
            if count == 7 { return lead + row(4, in: lower, gap: gap) }
            return lead + mosaic(remaining, in: lower, gap: gap)
        }

        private func split(_ box: CGRect, gap: CGFloat, rightCount: Int, fraction: CGFloat) -> [CGRect] {
            let leftWidth = ((box.width - gap) * fraction).rounded()
            let left = CGRect(x: box.minX, y: box.minY, width: leftWidth, height: box.height)
            let rightHeight = rightCount == 1 ? box.height : floor((box.height - gap) / 2)
            var result = [left]
            for columnIndex in 0..<rightCount {
                let y = box.minY + CGFloat(columnIndex) * (rightHeight + gap)
                result.append(CGRect(x: left.maxX + gap, y: y, width: box.width - leftWidth - gap, height: rightHeight))
            }
            return result
        }

        private func row(_ count: Int, in box: CGRect, gap: CGFloat) -> [CGRect] {
            let stride = (box.width + gap) / CGFloat(count)
            return (0..<count).map { i in
                let x = box.minX + CGFloat(i) * stride
                return CGRect(x: x.rounded(), y: box.minY, width: (x + stride - gap).rounded() - x.rounded(), height: box.height)
            }
        }

        private func mosaic(_ count: Int, in box: CGRect, gap: CGFloat) -> [CGRect] {
            if count == 3 && box.height > box.width * 0.72 {
                return split(box, gap: gap, rightCount: 2, fraction: 0.56)
            }
            if count <= 3 { return row(count, in: box, gap: gap) }
            let first = count / 2
            let last = count - first
            let fraction = 1 / (1 + pow(CGFloat(first) / CGFloat(last), 0.7))
            let height = ((box.height - gap) * fraction).rounded()
            let upper = CGRect(x: box.minX, y: box.minY, width: box.width, height: height)
            let lower = CGRect(x: box.minX, y: upper.maxY + gap, width: box.width, height: box.height - height - gap)
            return row(first, in: upper, gap: gap) + row(last, in: lower, gap: gap)
        }
    }
}

// MARK: - Artwork

private extension SipCollageRenderer {
    static let ink = UIColor(Color.espressoBrown)
    static let mint = UIColor(Color.mugshotMint)
    static let sage = UIColor(Color.mugshotSageText)
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let camera = UIImage(named: MugsyCatalogPose.cameraCompanion.assetName)
    static let tasting = UIImage(named: MugsyCatalogPose.tasteExplorer.assetName)
    static let logo = UIImage(named: "MugshotAppIcon")

    static let outlinedSticker: UIImage = {
        let size = CGSize(width: 400, height: 400)
        let renderer = UIGraphicsImageRenderer(size: size, format: bitmapFormat(opaque: false))
        let mask = renderer.image { _ in
            tasting?.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(origin: .zero, size: size))
        }
        return renderer.image { _ in
            let bounds = CGRect(origin: .zero, size: size)
            for step in 0..<26 {
                let angle = CGFloat(step) * .pi / 13
                mask.draw(in: bounds.offsetBy(dx: cos(angle) * 13, dy: sin(angle) * 13))
            }
            tasting?.draw(in: bounds)
        }
    }()

    struct Canvas {
        let cg: CGContext
        let size: CGSize
        let scale: CGFloat
        var bounds: CGRect { CGRect(origin: .zero, size: size) }

        func draw(_ items: [SipCollageItem], layout: Layout, sticker: Bool) {
            let post = layout.post
            let primary = items[0]
            let frames = layout.frames
            switch layout.style {
            case .receipt:
                if !post {
                    if primary.image != nil { backdrop(primary, lead: frames[0], dark: false) }
                    else { fill(bounds, mint) }
                    ticket()
                }
                brand(y: post ? 106 : 326)
                for (item, frame) in zip(items, frames) { paint(item, in: frame) }
                receiptText(primary, layout: layout)
                if sticker, primary.image != nil {
                    companion(x: post ? 982 : 959, y: layout.receiptBottom - 12, side: items.count > 6 ? 176 : 208)
                }
            case .prints where items.count >= 3:
                backdrop(primary, lead: frames[0], dark: true)
                fade(y: size.height - 480, height: 480, from: 0, to: 0.68)
                brand(y: post ? 124 : 333, labelX: 286.5)
                let angles: [CGFloat] = [-2.5, 4, -3, 2, -3, 4, -2, 3, -3, 2]
                for (index, box) in frames.enumerated() {
                    let pad = min(14, min(box.width, box.height) * 0.042)
                    var paper = box.insetBy(dx: -pad, dy: -pad)
                    paper.size.height += pad * 0.72
                    let angle = angles[index] * (items.count < 6 ? 0.017 : 0.012)
                    instant(items[index], in: box, paper: paper, angle: angle)
                }
                metadata(primary, mid: post ? 1171 : 1510, light: true, factor: 0.98)
                if sticker { companion(x: 924, y: layout.printsBottom - 5, side: items.count > 6 ? 182 : 215) }
            case .edge where items.count > 1:
                for (item, frame) in zip(items, frames) { paint(item, in: frame) }
                brand(y: layout.edgeTop + (post ? 92 : 104))
                metadata(primary, mid: layout.edgeTop + (post ? 237 : 255), light: false, factor: 0.93)
                if sticker { companion(x: 942, y: layout.edgeTop, side: 176) }
            default:
                paint(primary, in: bounds)
                fade(y: 0, height: post ? 435 : 670, from: 0.29, to: 0)
                brand(y: post ? 125 : 333, labelX: 86)
                if items.count == 2 {
                    instant(items[1], in: frames[1], paper: layout.printCard, angle: .pi / 30)
                    if sticker { companion(x: 595, y: post ? 643 : 900, side: 236) }
                }
                fade(y: post ? 893 : 1134, height: post ? 457 : 786, from: 0, to: 0.91)
                metadata(primary, mid: post ? 1175 : 1500, light: true, factor: 1, centered: false)
                if sticker, items.count == 1 { companion(x: 905, y: post ? 914 : 1205, side: 218) }
            }
        }

        func roundup(_ items: [SipCollageItem]) {
            let three = items.count == 3
            let split: CGFloat = three ? 1010 : 955
            for (index, item) in items.enumerated() {
                let upper = index < (three ? 1 : items.count / 2)
                let wide = items.count == 2 || (three && upper)
                let right = !wide && (three ? index == 2 : index % 2 == 1)
                let frame = CGRect(x: right ? 545 : 0, y: upper ? 0 : split + 10,
                                   width: wide ? 1080 : 535, height: upper ? split : 1910 - split)
                let base: CGFloat = upper ? split - 78 : 1586
                let left: CGFloat = right ? 26 : 86
                let end: CGFloat = right || wide ? 86 : 26
                let width = frame.width - left - end
                let factor: CGFloat = wide ? 0.76 : 0.52
                cg.saveGState()
                cg.clip(to: frame)
                paint(item, in: frame)
                fade(y: base - 275, height: 318, from: 0, to: 0.78)
                if !upper {
                    fill(CGRect(x: frame.minX, y: base + 43, width: frame.width, height: 350), ink.withAlphaComponent(0.78))
                }
                line(item.drink, rating: item.sipRating, y: base - (item.cafe.isEmpty ? 0 : 69 * factor),
                     drink: true, light: true, factor: factor, left: frame.minX + left, width: width)
                line(item.cafe, rating: item.cafeRating, y: base, drink: false, light: true,
                     factor: factor, left: frame.minX + left, width: width)
                cg.restoreGState()
            }
            fade(y: 0, height: 560, from: 0.58, to: 0)
            brand(y: 324, labelX: 86)
            let circle = CGRect(x: 486, y: split - 49, width: 108, height: 108)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: circle)
            cg.setStrokeColor(sage.withAlphaComponent(0.7).cgColor)
            cg.setLineWidth(2)
            cg.strokeEllipse(in: circle.insetBy(dx: 1, dy: 1))
            cg.setLineDash(phase: 0, lengths: [3, 5])
            cg.strokeEllipse(in: circle.insetBy(dx: 8, dy: 8))
            tasting?.draw(in: circle.insetBy(dx: 2, dy: 2).offsetBy(dx: -3, dy: -10))
        }

        func fill(_ frame: CGRect, _ color: UIColor, radius: CGFloat = 0) {
            color.setFill()
            UIBezierPath(roundedRect: frame, cornerRadius: radius).fill()
        }

        func shadow(_ blur: CGFloat, _ offset: CGFloat, _ opacity: CGFloat, draw: () -> Void) {
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: offset * scale),
                         blur: blur * scale, color: ink.withAlphaComponent(opacity).cgColor)
            draw()
            cg.restoreGState()
        }

        func paint(_ item: SipCollageItem, in frame: CGRect) {
            cg.saveGState()
            defer { cg.restoreGState() }
            cg.clip(to: frame)
            if let image = item.image {
                image.draw(in: item.crop.imageRect(size: image.size, in: frame))
            } else {
                fill(frame, UIColor(Color.sandBeige))
                let side = min(frame.width, frame.height) * 0.84
                camera?.draw(in: CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side))
            }
        }

        func instant(_ item: SipCollageItem, in frame: CGRect, paper: CGRect, angle: CGFloat) {
            cg.saveGState()
            cg.translateBy(x: paper.midX, y: paper.midY)
            cg.rotate(by: angle)
            cg.translateBy(x: -paper.midX, y: -paper.midY)
            shadow(26, 9, 0.38) { fill(paper, .white, radius: 3) }
            paint(item, in: frame)
            cg.restoreGState()
        }

        func fade(y: CGFloat, height: CGFloat, from: CGFloat, to: CGFloat) {
            let colors = [ink.withAlphaComponent(from).cgColor, ink.withAlphaComponent(to).cgColor]
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                            colors: colors as CFArray, locations: nil) else { return }
            cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: y), end: CGPoint(x: 0, y: y + height), options: [])
        }

        func companion(x: CGFloat, y: CGFloat, side: CGFloat) {
            shadow(15, 7, 0.42) {
                outlinedSticker.draw(in: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
            }
        }

        func backdrop(_ item: SipCollageItem, lead: CGRect, dark: Bool) {
            guard let image = item.image else { return }
            // Blur only a tiny thumbnail, even when the source is a full-resolution camera photo.
            let thumbnail = UIGraphicsImageRenderer(size: CGSize(width: 54, height: 96), format: bitmapFormat())
                .image { _ in
                    var source = CGRect(x: 0, y: 0, width: 54, height: 96)
                    if item.crop != SipCollageCrop() {
                        // Exclude any area the user deliberately cropped out, even in the background.
                        let crop = item.crop.imageRect(size: image.size, in: CGRect(origin: .zero, size: lead.size))
                        source = crop.applying(CGAffineTransform(scaleX: 54 / lead.width, y: 96 / lead.height))
                    }
                    image.draw(in: source)
                }
            if let source = CIImage(image: thumbnail),
               let blur = context.createCGImage(source.clampedToExtent().applyingGaussianBlur(sigma: 4.5), from: source.extent) {
                UIImage(cgImage: blur).draw(in: bounds)
            } else {
                fill(bounds, UIColor(Color.sandBeige))
            }
            fill(bounds, ink.withAlphaComponent(dark ? 0.33 : 0.14))
        }

        func ticket() {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 44, y: 184))
            for i in 0..<31 {
                path.addLine(to: CGPoint(x: 60 + CGFloat(i) * 32, y: 170))
                path.addLine(to: CGPoint(x: 76 + CGFloat(i) * 32, y: 184))
            }
            path.addLine(to: CGPoint(x: 1036, y: 1706))
            for i in (0..<31).reversed() {
                path.addLine(to: CGPoint(x: 60 + CGFloat(i) * 32, y: 1720))
                path.addLine(to: CGPoint(x: 44 + CGFloat(i) * 32, y: 1706))
            }
            path.close()
            shadow(36, 14, 0.28) {
                UIColor.white.setFill()
                path.fill()
            }
        }
    }
}

// MARK: - Typesetting and brand lockup

private extension SipCollageRenderer {
    struct Lettering {
        let font: UIFont
        let tracking: CGFloat

        init(size: CGFloat, serif: Bool = false, weight: UIFont.Weight = .regular) {
            let system = UIFont.systemFont(ofSize: size, weight: weight)
            if serif, let descriptor = system.fontDescriptor.withDesign(.serif) {
                font = UIFont(descriptor: descriptor, size: size)
            } else {
                font = system
            }
            tracking = size * (serif ? -0.035 : -0.017)
        }

        private var attributes: [NSAttributedString.Key: Any] { [.font: font, .kern: tracking] }

        func width(of text: String) -> CGFloat {
            (text as NSString).size(withAttributes: attributes).width
        }

        func draw(_ text: String, x: CGFloat, baseline: CGFloat, color: UIColor) {
            var attrs = attributes
            attrs[.foregroundColor] = color
            (text as NSString).draw(at: CGPoint(x: x, y: baseline - font.ascender), withAttributes: attrs)
        }

        func shortened(_ text: String, to width: CGFloat) -> String {
            guard self.width(of: text) > width else { return text }
            var low = 0
            var high = text.count
            while low < high {
                let middle = (low + high + 1) / 2
                if self.width(of: String(text.prefix(middle)) + "…") <= width {
                    low = middle
                } else {
                    high = middle - 1
                }
            }
            return text.prefix(low).trimmingCharacters(in: .whitespaces) + "…"
        }
    }

    /// For a long drink name balance the two lines, reserving room for the rating on the last.
    struct TitleBreak {
        let first: String
        let last: String
        let size: CGFloat

        init?(_ item: SipCollageItem) {
            let face = Lettering(size: 61, serif: true)
            let rated = (item.sipRating ?? 0) > 0
            guard face.width(of: item.drink) + (rated ? 168 : 0) > 904 else { return nil }
            let words = item.drink.split(whereSeparator: \.isWhitespace)
            guard words.count > 1 else { return nil }
            var split = 1
            var optimal = CGFloat.greatestFiniteMagnitude
            for index in 1..<words.count {
                let a = face.width(of: words.prefix(index).joined(separator: " "))
                let b = face.width(of: words.dropFirst(index).joined(separator: " ")) + (rated ? 143 : 0)
                if max(a, b) < optimal {
                    optimal = max(a, b)
                    split = index
                }
            }
            first = words.prefix(split).joined(separator: " ")
            last = words.dropFirst(split).joined(separator: " ")
            size = min(66, max(46, floor(61 * 886 / optimal)))
        }
    }
}

private extension SipCollageRenderer.Canvas {
    typealias Face = SipCollageRenderer.Lettering

    func brand(y: CGFloat, labelX: CGFloat? = nil) {
        let face = Face(size: labelX == nil ? 87 : 73, serif: true)
        let width = 148 + 37 + face.width(of: "Mugshot")
        let x = labelX.map { $0 + 13 } ?? (1080 - width) / 2
        if let labelX {
            shadow(22, 5, 0.2) {
                fill(CGRect(x: labelX, y: y - 82, width: width + 67, height: 164), .white, radius: 30)
            }
        } else {
            cg.saveGState()
            cg.setLineDash(phase: 0, lengths: [10, 11])
            cg.setLineWidth(2)
            cg.setStrokeColor(SipCollageRenderer.mint.cgColor)
            cg.move(to: CGPoint(x: 86, y: y))
            cg.addLine(to: CGPoint(x: x - 43, y: y))
            cg.move(to: CGPoint(x: x + width + 43, y: y))
            cg.addLine(to: CGPoint(x: 994, y: y))
            cg.strokePath()
            cg.restoreGState()
        }
        SipCollageRenderer.logo?.draw(in: CGRect(x: x, y: y - 74, width: 148, height: 148))
        face.draw("Mugshot", x: x + 185, baseline: y + face.font.pointSize * 0.305, color: SipCollageRenderer.ink)
    }

    func line(_ text: String, rating: Double?, y: CGFloat, drink: Bool, light: Bool, factor: CGFloat,
              left: CGFloat = 86, width: CGFloat = 908, centered: Bool = false, fixed: CGFloat? = nil) {
        guard !text.isEmpty else { return }
        var size = fixed ?? (drink ? 92 : 54) * factor
        let minimum = (drink ? 49 : 41) * factor
        var scoreSize = (drink ? 65 : 48) * factor
        if drink, fixed != nil { scoreSize = min(scoreSize, size * 0.76) }
        let scoreFace = Face(size: scoreSize, weight: .semibold)
        let score = rating.flatMap { $0 > 0 && $0 <= 5 ? String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), $0) : nil }
        let gap = (drink ? 34 : 28) * factor
        let reserved = score.map { scoreFace.width(of: $0) + gap * 2 } ?? 0
        var face = Face(size: size, serif: drink, weight: drink ? .regular : .medium)
        while size > minimum && face.width(of: text) > width - reserved {
            size -= 1
            face = Face(size: size, serif: drink, weight: drink ? .regular : .medium)
        }
        let label = face.shortened(text, to: width - reserved)
        let labelWidth = face.width(of: label)
        let x = centered ? left + (width - reserved - labelWidth) / 2 : left
        let tint = drink ? SipCollageRenderer.ink : UIColor(Color.roastBrown)
        face.draw(label, x: x, baseline: y, color: light ? .white : tint)
        if let score {
            let bar = x + labelWidth + gap
            fill(CGRect(x: bar - 2 * factor, y: y - scoreSize * 0.8, width: 4 * factor, height: scoreSize * 0.83),
                 light ? SipCollageRenderer.mint : UIColor(Color.mugshotSage), radius: 2 * factor)
            scoreFace.draw(score, x: bar + gap, baseline: y, color: light ? .white : SipCollageRenderer.sage)
        }
    }

    func metadata(_ item: SipCollageItem, mid: CGFloat, light: Bool, factor: CGFloat, centered: Bool = true) {
        let paint = {
            line(item.drink, rating: item.sipRating, y: mid + (item.cafe.isEmpty ? 27 : -10) * factor,
                 drink: true, light: light, factor: factor, centered: centered)
            line(item.cafe, rating: item.cafeRating, y: mid + 74 * factor,
                 drink: false, light: light, factor: factor, centered: centered)
        }
        if light { shadow(21, 3, 0.62, draw: paint) }
        else { paint() }
    }

    func receiptText(_ item: SipCollageItem, layout: SipCollageRenderer.Layout) {
        guard let wrap = layout.wrap else {
            metadata(item, mid: layout.post ? 1184 : 1505, light: false, factor: 0.985)
            return
        }
        let baseline: CGFloat = (layout.post ? 1179 : 1491) + (item.cafe.isEmpty ? 0 : 28)
        line(wrap.first, rating: nil, y: baseline - 74, drink: true, light: false,
             factor: 0.9, centered: true, fixed: wrap.size)
        line(wrap.last, rating: item.sipRating, y: baseline, drink: true, light: false,
             factor: 0.9, centered: true, fixed: wrap.size)
        line(item.cafe, rating: item.cafeRating, y: baseline + 78, drink: false, light: false,
             factor: 0.96, centered: true)
    }
}
