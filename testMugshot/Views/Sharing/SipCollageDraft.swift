import UIKit

/// The export model owns no caption, journal, precise location, or link.
struct SipCollageSource: Identifiable {
    let id: UUID
    let visibility: VisitVisibility
    let drink: String
    let cafe: String
    let sipRating: Double?
    let cafeRating: Double?
    let photos: [UIImage]

    init(id: UUID, visibility: VisitVisibility, context: JournalEntryContext, drink: String,
         place: String, sip: Double, cafe: Double?, photos: [UIImage], cover: UIImage? = nil) {
        self.id = id
        self.visibility = visibility
        self.drink = Self.clean(drink)
        switch context {
        case .cafe: self.cafe = Self.clean(place)
        case .home, .recipe: self.cafe = "At home"
        case .elsewhere: self.cafe = ""
        }
        sipRating = Self.rating(sip)
        cafeRating = context == .cafe ? Self.rating(cafe) : nil
        var ordered = photos
        if let cover {
            if ordered.isEmpty {
                ordered = [cover]
            } else if let index = ordered.firstIndex(where: { $0 === cover }), index > 0 {
                let lead = ordered.remove(at: index)
                ordered.insert(lead, at: 0)
            }
        }
        self.photos = ordered
    }

    private static func clean(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(100))
    }

    private static func rating(_ score: Double?) -> Double? {
        guard let score, score > 0, score <= 5 else { return nil }
        return score
    }
}

struct SipCollageDraft {
    let source: SipCollageSource
    var style: SipCollageStyle = .receipt
    var format: SipCollageFormat = .story
    var sticker = true
    var ratings = true
    var showCafe = true
    var additional: [SipCollageSource] = []
    var crops: [Int: SipCollageCrop] = [:]
    private(set) var selected: [Int]

    init(source: SipCollageSource) {
        self.source = source
        selected = Array(source.photos.indices)
    }

    mutating func select(_ indices: [Int]) {
        var seen: Set<Int> = []
        let selection = indices.filter { source.photos.indices.contains($0) && seen.insert($0).inserted }
        guard !selection.isEmpty else { return }
        selected = selection
        if selected.count == 1 && style == .prints { style = .receipt }
    }

    static func requiresWarning(requested: VisitVisibility, saved: VisitVisibility?,
                                additional: [SipCollageSource]) -> Bool {
        requested != .everyone || saved != .everyone || additional.contains { $0.visibility != .everyone }
    }

    var grouped: Bool { !additional.isEmpty }
    var output: SipCollageFormat { grouped ? .story : format }
    var sources: [SipCollageSource] { [source] + additional }
    var title: String { grouped ? "\(sources.count) sips" : source.drink }

    var items: [SipCollageItem] {
        func item(_ sip: SipCollageSource, index: Int? = nil) -> SipCollageItem {
            SipCollageItem(
                image: index.map { sip.photos[$0] } ?? sip.photos.first,
                drink: sip.drink,
                cafe: showCafe ? sip.cafe : "",
                sipRating: ratings ? sip.sipRating : nil,
                cafeRating: ratings && showCafe ? sip.cafeRating : nil,
                crop: index.flatMap { crops[$0] } ?? SipCollageCrop()
            )
        }
        if grouped {
            return [item(source, index: selected.first)] + additional.map { item($0) }
        }
        if selected.isEmpty { return [item(source)] }
        return selected.map { item(source, index: $0) }
    }

    func artwork(width: CGFloat = 1080) -> UIImage {
        SipCollageRenderer.render(items: items, style: style, format: output, sticker: sticker,
                                  group: grouped, width: width)
    }
}
