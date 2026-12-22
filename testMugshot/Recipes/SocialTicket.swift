#if DEBUG
import Foundation

/// One post with independent decisions. Only confirmed IDs can pass a direct
/// save. A delayed instruction is private, bounded to this source and optional
/// per item. Only a committed record ID counts as a completed save.
struct SocialTicket: Identifiable, Codable, Equatable, Sendable {
    enum Action: String, Codable { case selection, whenReady, linkOnly, review }
    enum PreviewStatus: String, Codable { case found, noDetails, unavailable }
    struct CafeSource: Codable, Equatable, Sendable {
        let placeID: String
        let tip: String
    }

    let id: UUID
    let owner: String
    let source: String
    let created: Date
    var revision = 0
    var findings: SocialFindings
    var excluded: Set<UUID> = []
    var reviewed: Set<UUID> = []
    private(set) var action: Action?
    private(set) var confirmed: Set<UUID> = []
    private(set) var completed: [UUID: UUID] = [:]
    private(set) var cafeSources: [CafeSource] = []
    var needsLookup = false
    var media: SocialMediaKind?
    private(set) var previewStatus: PreviewStatus?
    var requestAnalysis: Bool?
    var analysisUnavailable: Bool?

    static var analysisPilot: Bool {
        #if MUGSHOT_SOCIAL_READ_PILOT
        true
        #else
        false
        #endif
    }

    var mayRequestAnalysis: Bool {
        media == .movie && owner.hasPrefix("user.") && UUID(uuidString: String(owner.dropFirst(5))) != nil
    }
    var needsSync: Set<String> = []
    var unavailable = false
    var reviewStarted: Date?
    var expires: Date { (reviewStarted ?? created).addingTimeInterval(7 * 86_400) }

    init(owner: String, source: String, findings: SocialFindings, id: UUID = UUID(), created: Date = Date()) {
        self.id = id
        self.owner = owner
        self.source = SocialPostLink(source)?.url.absoluteString ?? ""
        self.created = created
        self.findings = findings
    }

    var platform: String { SocialPostLink(source)?.platform.rawValue ?? "Shared media" }
    var pendingIDs: Set<UUID> {
        Set(findings.recipes.map(\.id) + findings.cafes.map(\.id)).subtracting(excluded).subtracting(completed.keys)
    }
    var isFinished: Bool { !completed.isEmpty && pendingIDs.isEmpty && media == nil }
    var title: String {
        if let first = findings.recipes.first?.reviewTitle ?? findings.cafes.first?.name {
            let more = findings.recipes.count + findings.cafes.count - 1
            return more > 0 ? "\(first) + \(more) more" : first
        }
        if media != nil { return platform + " · Reading" }
        if unavailable { return "Couldn’t read this video" }
        if source.isEmpty && !isFinished { return "No clear match" }
        return platform + " · " + (isFinished ? "Saved" : "Link")
    }

    var reviewHeading: String {
        let drinks = findings.recipes.count
        let cafes = findings.cafes.count
        if cafes == 0 {
            if drinks == 1 { return findings.recipes[0].drink.name }
            return "\(drinks) recipes to make"
        }
        if drinks == 0 { return cafes == 1 ? "A cafe to try" : "\(cafes) cafes to try" }
        if drinks == 1 && cafes == 1 { return "A drink and a place to try" }
        let recipes = drinks == 1 ? "1 recipe" : "\(drinks) recipes"
        let places = cafes == 1 ? "1 cafe" : "\(cafes) cafes"
        return recipes + " and " + places
    }

    var selectedIDs: Set<UUID> {
        let places = findings.cafes.filter { $0.chosen != nil }.map(\.id)
        let drinks = findings.recipes.filter { $0.canSave && ($0.isCompleteForSocialSave || reviewed.contains($0.id)) }.map(\.id)
        return Set(places + drinks).intersection(pendingIDs)
    }

    var canCheckLink: Bool {
        !source.isEmpty && media == nil && findings.isEmpty && completed.isEmpty &&
            (action == nil || action == .linkOnly)
    }

    mutating func requestPreview() {
        guard canCheckLink else { return }
        previewStatus = nil
        media = .preview
        confirm(.whenReady)
    }

    mutating func finishPreview(_ result: SocialFindings?) {
        guard media == .preview, action == .whenReady else { return }
        media = nil
        guard var result, !result.isEmpty else {
            confirm(.linkOnly)
            previewStatus = result == nil ? .unavailable : .noDetails
            return
        }
        // A preview can stand for only part of a post. A cover is never
        // enough to confirm a recipe or choose a branch without review.
        result.incomplete = true
        for index in result.recipes.indices {
            result.recipes[index].warn("Check the recipe against the original post.")
        }
        findings = result
        previewStatus = .found
        needsLookup = !result.cafes.isEmpty
    }

    mutating func confirm(_ decision: Action) {
        switch decision {
        case .selection:
            guard !selectedIDs.isEmpty else { return }
            confirmed = selectedIDs
        case .whenReady, .review:
            guard media != nil || !pendingIDs.isEmpty else { return }
            // A place explicitly chosen while other branches are still being
            // checked must not turn back into a question after leaving.
            let choices = Set(findings.cafes.filter(\.confirmedManually).map(\.id)).union(reviewed)
            confirmed = decision == .whenReady ? selectedIDs.intersection(choices) : []
        case .linkOnly:
            guard !source.isEmpty, completed.isEmpty else { return }
            findings = .init()
            media = nil
            requestAnalysis = nil
            needsLookup = false
            confirmed = []
        }
        action = decision
        findings.recipes.removeAll { excluded.contains($0.id) }
        findings.cafes.removeAll { excluded.contains($0.id) }
    }

    func readyIDs(automatic: Bool) -> Set<UUID> {
        switch action {
        case .selection:
            return confirmed.intersection(selectedIDs)
        case .whenReady where automatic && !findings.incomplete && media == nil:
            let places = findings.cafes.filter { $0.chosen != nil && !$0.confirmedManually }.map(\.id)
            let drinks = findings.recipes.filter(\.isCompleteForSocialSave).map(\.id)
            return Set(places + drinks).union(confirmed.intersection(selectedIDs)).intersection(pendingIDs)
        default: return []
        }
    }

    mutating func complete(_ item: UUID, record: UUID) {
        guard pendingIDs.contains(item) else { return }
        if let cafe = findings.cafes.first(where: { $0.id == item }), let place = cafe.chosen {
            if !cafeSources.contains(where: { $0.placeID == place.id }) {
                cafeSources.append(.init(placeID: place.id, tip: cafe.tip))
            }
            if owner != "guest" { needsSync.insert(place.id) }
        }
        completed[item] = record
        confirmed.remove(item)
        findings.recipes.removeAll { $0.id == item }
        findings.cafes.removeAll { $0.id == item }
        reviewed.remove(item)
    }

    mutating func clearUnfinished() {
        findings = .init()
        media = nil
        requestAnalysis = nil
        needsLookup = false
        unavailable = false
        confirmed = []
        reviewed = []
        excluded = []
    }

    mutating func minimize() {
        for index in findings.recipes.indices {
            findings.recipes[index].sourceText = ""
            findings.recipes[index].pendingText = nil
        }
    }

    var valid: Bool {
        guard action != nil, source.isEmpty || SocialPostLink(source)?.url.absoluteString == source,
              requestAnalysis != true || (mayRequestAnalysis && action == .whenReady),
              action != .linkOnly || (!source.isEmpty && media == nil && findings.isEmpty),
              media != .preview || (!source.isEmpty && action == .whenReady && findings.isEmpty && completed.isEmpty),
              findings.recipes.count <= 8, findings.cafes.count <= 24,
              findings.recipes.allSatisfy({ $0.source == source && $0.pendingText == nil && $0.sourceText.isEmpty }),
              findings.cafes.allSatisfy({ $0.choices.count <= 12 && $0.choices.allSatisfy(\.valid) })
        else { return false }
        let all = findings.recipes.map(\.id) + findings.cafes.map(\.id)
        return Set(all).count == all.count && confirmed.isSubset(of: pendingIDs) &&
            Set(all).isDisjoint(with: completed.keys)
    }
}

enum SocialMediaKind: String, Codable, Sendable {
    case movie, preview
}
#endif
