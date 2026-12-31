#if DEBUG
import Foundation

/// The only material eligible for a model request. Never serialize the
/// ticket, source URL, audio, original movie or a full recognition transcript.
struct SocialReadingInput: Codable, Equatable, Sendable {
    let kind: String
    let position: Int
    let text: String
    var jpeg: Data?

    /// Public shares support the full timeline. A closing card, a subtitle
    /// correction or a short final utterance should compete on content even
    /// after hundreds of OCR frames. Keep ingredient lines intact.
    static func publicPost(caption: String, location: String?, media: [SocialEvidence],
                           images: [Int: Data], slides: Bool) -> [Self] {
        let duration = Int(SocialPublicPost.maxSeconds)
        let imageKind = slides ? "slide" : "frame"
        let times = images.keys.sorted().filter {
            (0...duration).contains($0) && (1...196_608).contains(images[$0]?.count ?? 0)
        }
        let selected = times.count <= 4 ? times : (0..<4).map { times[$0 * (times.count - 1) / 3] }
        var items = selected.map { Self(kind: imageKind, position: $0, text: "", jpeg: images[$0]) }
        var groups = [String: [Self]]()
        var seen = Set<String>()
        func append(_ kind: String, _ position: Int, _ text: String) {
            guard !text.isEmpty, (0...duration).contains(position) else { return }
            let cleaned = text.replacingOccurrences(
                of: #"(?i)(?:(?:\w+://|www\.|(?:tiktok|instagram)\.com\b)\S*|\S*@\S*|\b\d{10,}\b|\b[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}\b)"#,
                with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[\x00-\x09\x0B-\x1F\x7F]"#, with: " ", options: .regularExpression)
            var value = ""
            func flush() {
                guard !value.isEmpty else { return }
                defer { value = "" }
                // Decimal points and delimiters distinguish two measurements.
                let key = kind + "\n" + value.lowercased()
                guard seen.insert(key).inserted else { return }
                groups[kind, default: []].append(Self(kind: kind, position: position, text: value))
            }
            for line in cleaned.split(whereSeparator: \.isNewline) {
                let row = String(line).recipeTrim
                guard !row.isEmpty else { continue }
                if value.utf8.count + row.utf8.count + 1 > 1_024 { flush() }
                if row.utf8.count <= 1_024 {
                    if !value.isEmpty { value += "\n" }
                    value += row
                } else {
                    for word in row.split(whereSeparator: \.isWhitespace) where word.utf8.count <= 1_024 {
                        if value.utf8.count + word.utf8.count + 1 > 1_024 { flush() }
                        if !value.isEmpty { value += " " }
                        value += word
                    }
                }
            }
            flush()
        }
        append("caption", 0, caption)
        if let location { append("location", 0, location) }
        for item in media where item.channel != .noticeOnly {
            let kind = item.isSupportingDetail ? "description" : (item.channel == .timed ? "subtitle" : item.kind.rawValue)
            append(kind, item.position, item.text)
        }
        // Select across channels, then restore chronology. Prioritize the
        // actual photographed text, measurements, corrections and both ends.
        let kinds = ["location", "caption", "speech", "subtitle", "slide", "frame", "description"]
        let ordered = kinds.map { kind -> [Self] in
            guard let values = groups[kind] else { return [] }
            let ranked = values.enumerated().map { i, value -> (Int, Int) in
                var rank = i == 0 || i == values.count - 1 ? 4 : 0
                if value.kind == imageKind && selected.contains(value.position) { rank += 8 }
                if value.text.range(of: #"(?i)\d\s*(?:ml|mg|g|oz|tsp|tbsp|shots?|cups?)\b|\b(?:correction|instead|roasters|cafe|coffee)\b"#,
                                    options: .regularExpression) != nil { rank += 2 }
                return (i, rank)
            }
            let priority = ranked.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
            return priority.map { values[$0.0] }
        }
        var budget = 8_192
        for i in 0..<(ordered.map(\.count).max() ?? 0) {
            for group in ordered where group.indices.contains(i) {
                let item = group[i]
                guard item.text.utf8.count <= budget else { continue }
                if item.kind == imageKind,
                   let index = items.firstIndex(where: { $0.kind == imageKind && $0.position == item.position && $0.text.isEmpty }) {
                    items[index] = Self(kind: item.kind, position: item.position, text: item.text, jpeg: items[index].jpeg)
                } else if items.count < 24 { items.append(item) }
                else { continue }
                budget -= item.text.utf8.count
            }
        }
        // All chunks at a timestamp must retain the source order, even if
        // the selection algorithm prioritized a correction at the end.
        return items.sorted { lhs, rhs in
            if lhs.position != rhs.position { return lhs.position < rhs.position }
            if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
            let order = groups[lhs.kind] ?? []
            return (order.firstIndex { $0.text == lhs.text } ?? 0) < (order.firstIndex { $0.text == rhs.text } ?? 0)
        }
    }

    /// Supplied movies keep their original, narrower consent contract.
    static func build(evidence: [SocialEvidence], images: [Int: Data]) -> [Self] {
        var items = [Self]()
        var budget = 8_192
        var seen = Set<String>()
        for t in images.keys.sorted() where (0...90).contains(t) && items.count < 4 {
            if let image = images[t], (1...196_608).contains(image.count) {
                items.append(Self(kind: "frame", position: t, text: "", jpeg: image))
            }
        }
        // Interleave sources before applying the budget so dense overlays
        // cannot crowd out the spoken method. Restore time order below.
        let speech = evidence.prefix(80).filter { $0.kind == .speech }
        let visible = evidence.prefix(80).filter { $0.kind != .speech }
        var candidates = [SocialEvidence]()
        for index in 0..<max(speech.count, visible.count) {
            if index < speech.count { candidates.append(speech[index]) }
            if index < visible.count { candidates.append(visible[index]) }
        }
        for entry in candidates where (0...90).contains(entry.position) {
            let line = String(entry.text.prefix(2_048))
                .replacingOccurrences(of: #"(?i)(?:(?:\w+://|www\.)\S+|\S*@\S+)"#,
                                      with: "", options: .regularExpression)
                .recipeTrim
            guard !line.isEmpty, seen.insert(line.ingredientKey).inserted else { continue }
            var text = String(decoding: line.utf8.prefix(min(budget, 1_024)), as: UTF8.self)
            if text.last == "\u{FFFD}" { text.removeLast() }
            guard !text.isEmpty else { break }
            if entry.kind == .frame,
               let index = items.firstIndex(where: { $0.position == entry.position && $0.jpeg != nil && $0.text.isEmpty }) {
                items[index] = Self(kind: "frame", position: entry.position, text: text, jpeg: items[index].jpeg)
            } else if items.count < 24 {
                items.append(Self(kind: entry.kind.rawValue, position: entry.position, text: text))
            } else { break }
            budget -= text.utf8.count
        }
        return items.sorted { $0.position < $1.position }
    }
}
#endif
