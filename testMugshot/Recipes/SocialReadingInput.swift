#if DEBUG
import Foundation

/// The only material eligible for a model request. Never serialize the
/// ticket, source URL, audio, original movie or a full recognition transcript.
struct SocialReadingInput: Encodable, Sendable {
    let kind: String
    let position: Int
    let text: String
    var jpeg: Data?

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
