import Foundation

enum MugsyNotificationFamily: String, Codable, CaseIterable, Sendable {
    case firstMemory = "first_memory"
    case secondMemory = "second_memory"
    case photoMemory = "photo_memory"
    case repeatMemory = "repeat_memory"
    case homeMemory = "home_memory"
    case weeklyPour = "weekly_pour"
    case returnMemory = "return_memory"
    case onThisDay = "on_this_day"
}

struct MugsyNotificationCopyTemplate: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let family: MugsyNotificationFamily
    let title: String
    let body: String
    /// Raw MugsyCatalogPose identifier; Foundation-only selection stays testable.
    let pose: String
    let asset: String
    let requires: [String]
    let destination: String
    var angle: String? = nil
    var theme: String? = nil
    var occasionID: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, family, title, body, pose, asset, requires, destination, angle, theme
        case occasionID = "occasion_id"
    }
}

struct MugsyNotificationCopyUse: Equatable, Sendable {
    let templateID: String
    let usedAt: Date
}

/// The JSON in functions/_shared is the single reviewed copy authority. The app
/// bundles that same file; a missing or invalid registry cannot produce a send.
struct MugsyNotificationCopyCatalog: Codable, Sendable {
    let version: Int
    let locale: String
    let templates: [MugsyNotificationCopyTemplate]

    static let repeatCooldown: TimeInterval = 28 * 24 * 60 * 60
    static let allowedFacts: Set<String> = [
        "no_memory", "one_memory", "photo_interest", "repeat_available",
        "home_interest", "eligible_week", "return_eligible", "eligible_anniversary"
    ]
    // Bundled resources are immutable for this process. Each bank is read and
    // validated once, including a fail-closed nil result; custom fixture
    // bundles and init(data:) intentionally retain uncached validation.
    private static let mainVersionOne = read(version: 1, bundle: .main)
    private static let mainVersionTwo = read(version: 2, bundle: .main)

    init(data: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: data)
        try validate()
    }

    static func load(version: Int = 1, bundle: Bundle = .main) -> Self? {
        if bundle.bundleURL == Bundle.main.bundleURL {
            switch version {
            case 1: return mainVersionOne
            case 2: return mainVersionTwo
            default: return nil
            }
        }
        return read(version: version, bundle: bundle)
    }

    private static func read(version: Int, bundle: Bundle) -> Self? {
        guard [1, 2].contains(version),
              let url = bundle.url(forResource: "mugsy-copy-v\(version)", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Self(data: data)
    }

    func template(id: String) -> MugsyNotificationCopyTemplate? { templates.first { $0.id == id } }

    func select(
        family: MugsyNotificationFamily,
        facts: Set<String>,
        recentUses: [MugsyNotificationCopyUse],
        now: Date,
        rotationKey: String,
        activeOccasionIDs: Set<String> = []
    ) -> MugsyNotificationCopyTemplate? {
        let isLogging = family != .weeklyPour && family != .onThisDay
        let cooldown = version == 2 && isLogging ? 90 * 24 * 60 * 60 : Self.repeatCooldown
        let threshold = now.addingTimeInterval(-cooldown)
        let unavailable = Set(recentUses.filter { $0.usedAt > threshold }.map(\.templateID))
        let angleThreshold = now.addingTimeInterval(-30 * 24 * 60 * 60)
        let unavailableAngles = Set(recentUses.filter { $0.usedAt > angleThreshold }
            .compactMap { template(id: $0.templateID)?.angle })
        var eligible = templates.filter {
            $0.family == family && Set($0.requires).isSubset(of: facts)
                && !unavailable.contains($0.id)
                && (!(version == 2 && isLogging) || $0.angle.map { !unavailableAngles.contains($0) } == true)
                && ($0.occasionID == nil || activeOccasionIDs.contains($0.occasionID!))
        }.sorted { $0.id < $1.id }
        if version == 2 {
            let occasions = eligible.filter { $0.occasionID.map { activeOccasionIDs.contains($0) } == true }
            if !occasions.isEmpty { eligible = occasions }
        }
        guard !eligible.isEmpty else { return nil }
        // Swift's Hasher changes between processes. FNV-1a is stable across
        // launches and architectures; rotation keys stay outside analytics.
        let day = Int64(floor(now.timeIntervalSince1970 / 86400))
        let hash = "\(rotationKey):\(day)".utf8.reduce(UInt64(14695981039346656037)) {
            ($0 ^ UInt64($1)) &* 1099511628211
        }
        return eligible[Int(hash % UInt64(eligible.count))]
    }

    /// Safe presentation-only fallback. Transport always requires a validated
    /// registry. Contracts assert this preview matches the canonical variant.
    static var previewSecondMemory: MugsyNotificationCopyTemplate {
        load()?.templates.first { $0.id == "second_memory_1" }
            ?? MugsyNotificationCopyTemplate(
                id: "second_memory_1", family: .secondMemory,
                title: "The sequel could be good",
                body: "Had a sip worth keeping? There’s room for the next chapter.",
                pose: "firstSipCelebration", asset: "MugsyPoseCelebrate", requires: ["one_memory"],
                destination: "composer"
            )
    }

    private func validate() throws {
        guard [1, 2].contains(version), locale == "en", templates.count == (version == 1 ? 32 : 508),
              Set(templates.map(\.id)).count == templates.count else {
            throw CatalogError.invalidRegistry
        }
        for family in MugsyNotificationFamily.allCases {
            let variants = templates.filter { $0.family == family }
            if version == 1 || family == .weeklyPour || family == .onThisDay {
                guard Set(variants.map(\.id)) == Set((1...4).map { "\(family.rawValue)_\($0)" }) else {
                    throw CatalogError.invalidRegistry
                }
            } else if variants.isEmpty {
                throw CatalogError.invalidRegistry
            }
        }
        for template in templates {
            guard !template.title.isEmpty, template.title.count <= 64,
                  !template.body.isEmpty, template.body.count <= 160,
                  !template.requires.isEmpty,
                  Set(template.requires).isSubset(of: Self.allowedFacts),
                  Self.requiredFact(for: template.family).map({ template.requires.contains($0) }) == true,
                  !template.title.contains("\n"), !template.body.contains("\n") else {
                throw CatalogError.invalidRegistry
            }
            if version == 1 {
                guard Self.presentation(for: template.family) == [template.pose, template.asset, template.destination] else { throw CatalogError.invalidRegistry }
            } else {
                guard MugsyNotificationAttachmentPolicy.assetIdentifier(forPose: template.pose) == template.asset,
                      Self.presentation(for: template.family).last == template.destination,
                      template.id.hasPrefix(template.family.rawValue + "_"),
                      template.id.split(separator: "_").last.flatMap({ Int($0) }).map({ $0 > 0 && $0 <= 500 }) == true,
                      template.angle.map(Self.isMetadataID) == true,
                      template.theme.map(Self.isMetadataID) == true,
                      template.occasionID.map(Self.isMetadataID) ?? true else { throw CatalogError.invalidRegistry }
            }
        }
    }

    private static func isMetadataID(_ value: String) -> Bool {
        value.count <= 64 && value.range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil
    }

    private static func requiredFact(for family: MugsyNotificationFamily) -> String? {
        switch family {
        case .firstMemory: "no_memory"
        case .secondMemory: "one_memory"
        case .photoMemory: "photo_interest"
        case .repeatMemory: "repeat_available"
        case .homeMemory: "home_interest"
        case .weeklyPour: "eligible_week"
        case .returnMemory: "return_eligible"
        case .onThisDay: "eligible_anniversary"
        }
    }

    private static func presentation(for family: MugsyNotificationFamily) -> [String] {
        let presentation: (pose: String, destination: String) = switch family {
        case .firstMemory: ("helpfulGuide", "composer")
        case .secondMemory: ("firstSipCelebration", "composer")
        case .photoMemory: ("cameraCompanion", "composer")
        case .repeatMemory: ("cozyRitual", "repeat")
        case .homeMemory: ("carefulBuilder", "home")
        case .weeklyPour: ("journalKeeper", "weekly_pour")
        case .returnMemory: ("welcomeWave", "composer")
        case .onThisDay: ("heartKeeper", "memory")
        }
        return [presentation.pose,
                MugsyNotificationAttachmentPolicy.assetIdentifier(forFamily: family.rawValue) ?? "",
                presentation.destination]
    }

    enum CatalogError: Error { case invalidRegistry }
}
