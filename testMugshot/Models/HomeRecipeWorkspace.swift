import Foundation

enum HomeRecipeTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    /// New preparation recipes use this template regardless of beverage family.
    /// `coffee` remains decodable so existing immutable versions are untouched.
    case preparation, coffee, component, drink, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .preparation: return "Preparation"
        case .coffee: return "Coffee preparation"
        case .component: return "Ingredient or component"
        case .drink: return "Complete drink"
        case .custom: return "Start blank"
        }
    }
    var symbol: String {
        switch self {
        case .preparation, .coffee: return "cup.and.saucer"
        case .component: return "drop"
        case .drink: return "mug"
        case .custom: return "square.and.pencil"
        }
    }
}

enum HomeRecipeCalculation: String, Codable, CaseIterable, Sendable {
    case ratio, output
    var title: String { self == .ratio ? "Set by ratio" : "Set by yield" }
}

struct HomeRecipeTargets: Codable, Equatable, Sendable {
    var dose: Double?
    var ratio: Double?
    var output: Double?
    var calculation: HomeRecipeCalculation = .ratio
    var seconds: Double?
    var temperature: Double?
    var grind: String = ""
    var preinfusion: Double?
    var pressure: Double?
    var steepSeconds: Double?
    var dilution: String = ""

    var resolvedOutput: Double? {
        if calculation == .output { return output }
        guard let dose, dose > 0, let ratio, ratio > 0 else { return nil }
        return dose * ratio
    }
    var resolvedRatio: Double? {
        if calculation == .ratio { return ratio }
        guard let dose, dose > 0, let output, output > 0 else { return nil }
        return output / dose
    }

    mutating func setCalculation(_ newValue: HomeRecipeCalculation) {
        guard calculation != newValue else { return }
        if newValue == .output { output = resolvedOutput }
        if newValue == .ratio { ratio = resolvedRatio }
        calculation = newValue
    }
    var isValid: Bool {
        [dose, ratio, output, seconds, preinfusion, pressure, steepSeconds]
            .compactMap { $0 }.allSatisfy { $0.isFinite && $0 > 0 }
            && (temperature.map { $0.isFinite && $0 > -273.15 } ?? true)
    }
}

struct HomeRecipeReference: Codable, Equatable, Hashable, Sendable {
    var recipeID: UUID
    var versionID: UUID
}

struct HomeRecipePostAttachment: Codable, Equatable, Identifiable, Sendable {
    let versionID: UUID
    let audience: String
    let acknowledgesSharing: Bool
    var id: UUID { versionID }
}

struct HomeSavedRecipeReference: Codable, Equatable, Identifiable, Sendable {
    let recipeID: UUID
    let versionID: UUID
    let name: String
    var id: UUID { versionID }
}

struct HomeRecipeIngredient: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name = ""
    var amount: Double?
    var unit = "g"
    var recipe: HomeRecipeReference?
}

enum HomeWaterTargetMode: String, Codable, CaseIterable, Sendable {
    case cumulative, incremental
    var title: String { self == .cumulative ? "Pour to this total" : "Add this much" }
}

struct HomePreparationStep: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var instruction = ""
    var startSeconds: Double?
    var waitSeconds: Double?
    var waterGrams: Double?
    var waterMode: HomeWaterTargetMode = .cumulative
    var isHidden: Bool?
    var ingredientIDs: [UUID]?
}

enum HomeCustomFieldKind: String, Codable, CaseIterable, Sendable {
    case text, number, duration, choice
    var title: String {
        switch self {
        case .text: return "Text"
        case .number: return "Number + unit"
        case .duration: return "Duration"
        case .choice: return "Choice"
        }
    }
}

struct HomeCustomField: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var label = ""
    var kind: HomeCustomFieldKind = .text
    var value = ""
    var unit = ""
    var choices: [String] = []
    var isVisible = true
    /// Stable comparison key. The visible label can be renamed independently.
    var stableKey: String?
}

enum HomeRecipeMetric: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case dose, output, seconds, temperature, grind, preinfusion, pressure, steepSeconds, dilution
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dose: "Coffee dose (g)"
        case .output: "Yield or water (g)"
        case .seconds: "Target time (seconds)"
        case .temperature: "Temperature (°C)"
        case .grind: "Grinder setting"
        case .preinfusion: "Preinfusion (seconds)"
        case .pressure: "Pressure (bar)"
        case .steepSeconds: "Steep duration (seconds)"
        case .dilution: "Serving dilution"
        }
    }
    var numericKeyPath: WritableKeyPath<HomeRecipeTargets, Double?>? {
        switch self {
        case .dose: \.dose
        case .output: \.output
        case .seconds: \.seconds
        case .temperature: \.temperature
        case .preinfusion: \.preinfusion
        case .pressure: \.pressure
        case .steepSeconds: \.steepSeconds
        case .grind, .dilution: nil
        }
    }
}

struct HomeRecipeMetricConfiguration: Identifiable, Codable, Equatable, Sendable {
    var metric: HomeRecipeMetric
    var label: String
    var isVisible = true
    var id: String { metric.rawValue }
}

/// A reusable blueprint. Feedback and private attempt media never belong here.
struct HomeRecipeContent: Codable, Equatable, Sendable {
    var name = ""
    var template: HomeRecipeTemplate = .custom
    var method: HomeBrewMethod = .other
    /// Preserves a user-defined method name when no built-in method applies.
    var customMethodName = ""
    var targets = HomeRecipeTargets()
    var ingredients: [HomeRecipeIngredient] = []
    var steps: [HomePreparationStep] = []
    var fields: [HomeCustomField] = []
    var hiddenFields: Set<String> = []
    var servings: Double = 1
    var yieldDescription = ""
    var sourceURL = ""
    var creatorCredit = ""
    var sourceVersionID: UUID?
    var tags: [String] = []
    var notes = ""
    var coffee: CoffeeBagSnapshot?
    var equipment: [EquipmentSnapshot] = []
    /// Retained without guessing whether old measurements were targets or actuals.
    var legacyDetails: BrewDetails?
    var sourceReuseAllowed: Bool?
    var metricConfiguration: [HomeRecipeMetricConfiguration]?

    static func starting(_ template: HomeRecipeTemplate) -> Self {
        var content = Self()
        content.template = template
        if template == .coffee || template == .preparation {
            content.method = .espresso
            content.targets = defaultTargets(for: .espresso)
        }
        return content
    }

    static func defaultTargets(for method: HomeBrewMethod) -> HomeRecipeTargets {
        switch method {
        case .espresso:
            return HomeRecipeTargets(dose: 18, ratio: 2, calculation: .ratio, seconds: 28)
        case .pourOver:
            return HomeRecipeTargets(dose: 20, ratio: 15, calculation: .ratio, seconds: 180)
        case .aeroPress:
            return HomeRecipeTargets(dose: 15, ratio: 16, calculation: .ratio, seconds: 120)
        case .frenchPress:
            return HomeRecipeTargets(dose: 30, ratio: 16.67, calculation: .ratio, steepSeconds: 240)
        case .immersion:
            return HomeRecipeTargets(dose: 20, ratio: 16, calculation: .ratio, steepSeconds: 180)
        case .mokaPot:
            return HomeRecipeTargets(dose: 18, ratio: 8, calculation: .ratio, seconds: 300)
        case .siphon:
            return HomeRecipeTargets(dose: 20, ratio: 15, calculation: .ratio, seconds: 150, temperature: 94)
        case .turkishIbrik:
            return HomeRecipeTargets(dose: 10, ratio: 10, calculation: .ratio, seconds: 180)
        case .vietnamesePhin:
            return HomeRecipeTargets(dose: 20, ratio: 5, calculation: .ratio, seconds: 300, temperature: 96)
        case .coldBrew:
            return HomeRecipeTargets(dose: 100, ratio: 8, calculation: .ratio, steepSeconds: 57_600)
        case .flashBrew:
            return HomeRecipeTargets(dose: 20, ratio: 15, calculation: .ratio, seconds: 180, temperature: 94)
        case .batch:
            return HomeRecipeTargets(dose: 60, ratio: 16.67, calculation: .ratio, seconds: 360)
        case .percolator:
            return HomeRecipeTargets(dose: 30, ratio: 16, calculation: .ratio, seconds: 480)
        case .cowboyBoiled:
            return HomeRecipeTargets(dose: 30, ratio: 16, calculation: .ratio, steepSeconds: 240)
        case .instant:
            return HomeRecipeTargets(dose: 2, output: 240, calculation: .output, seconds: 30)
        case .pod:
            return HomeRecipeTargets(output: 180, calculation: .output, seconds: 30)
        case .traditionalMatcha:
            return HomeRecipeTargets(dose: 2, output: 70, calculation: .output, seconds: 20, temperature: 80)
        case .shakenMatcha:
            return HomeRecipeTargets(dose: 3, output: 90, calculation: .output, seconds: 20, temperature: 80)
        case .matchaLatte:
            return HomeRecipeTargets(dose: 3, output: 240, calculation: .output, seconds: 30, temperature: 80)
        case .whiskedHojicha:
            return HomeRecipeTargets(dose: 3, output: 70, calculation: .output, seconds: 20, temperature: 85)
        case .steepedHojicha:
            return HomeRecipeTargets(dose: 5, output: 300, calculation: .output, temperature: 90, steepSeconds: 180)
        case .hojichaLatte:
            return HomeRecipeTargets(dose: 4, output: 240, calculation: .output, seconds: 30, temperature: 85)
        case .westernTea:
            return HomeRecipeTargets(dose: 5, output: 300, calculation: .output, temperature: 90, steepSeconds: 180)
        case .gongfuTea:
            return HomeRecipeTargets(dose: 7, output: 100, calculation: .output, temperature: 95, steepSeconds: 20)
        case .coldBrewTea:
            return HomeRecipeTargets(dose: 10, output: 750, calculation: .output, steepSeconds: 28_800)
        case .icedTea:
            return HomeRecipeTargets(dose: 8, output: 500, calculation: .output, temperature: 90, steepSeconds: 240)
        case .chaiConcentrate:
            return HomeRecipeTargets(dose: 12, output: 400, calculation: .output, seconds: 480, temperature: 96)
        case .teaLatte:
            return HomeRecipeTargets(dose: 6, output: 240, calculation: .output, temperature: 95, steepSeconds: 240)
        case .milkFoam:
            return HomeRecipeTargets(output: 120, calculation: .output, seconds: 20)
        case .syrupSauce:
            return HomeRecipeTargets(output: 350, calculation: .output, seconds: 600)
        case .tonicSoda:
            return HomeRecipeTargets(output: 240, calculation: .output)
        case .blendedFrozen:
            return HomeRecipeTargets(output: 350, calculation: .output, seconds: 30)
        case .completeDrink:
            return HomeRecipeTargets(output: 300, calculation: .output)
        case .other:
            return HomeRecipeTargets()
        }
    }

    static func defaultSteps(for method: HomeBrewMethod) -> [HomePreparationStep] {
        guard method == .pourOver else { return [] }
        return [
            HomePreparationStep(instruction: "Bloom", waitSeconds: 40, waterGrams: 60, waterMode: .cumulative),
            HomePreparationStep(instruction: "Pour steadily", waterGrams: 180, waterMode: .cumulative),
            HomePreparationStep(instruction: "Finish the pour", startSeconds: 80, waterGrams: 300, waterMode: .cumulative)
        ]
    }

    mutating func changeMethod(from oldMethod: HomeBrewMethod, to newMethod: HomeBrewMethod) {
        if targets == Self.defaultTargets(for: oldMethod) || !isActionable {
            targets = Self.defaultTargets(for: newMethod)
        }
        if steps.isEmpty || Self.matchesDefaultSteps(steps, for: oldMethod) {
            steps = Self.defaultSteps(for: newMethod)
        }
        method = newMethod
    }

    private static func matchesDefaultSteps(_ steps: [HomePreparationStep], for method: HomeBrewMethod) -> Bool {
        let defaults = defaultSteps(for: method)
        guard steps.count == defaults.count else { return false }
        return zip(steps, defaults).allSatisfy { value, expected in
            value.instruction == expected.instruction && value.startSeconds == expected.startSeconds
                && value.waitSeconds == expected.waitSeconds && value.waterGrams == expected.waterGrams
                && value.waterMode == expected.waterMode && value.isHidden == expected.isHidden
        }
    }

    var defaultMetrics: [HomeRecipeMetric] {
        switch method {
        case .espresso: [.dose, .output, .seconds, .grind, .temperature, .preinfusion, .pressure]
        case .pourOver, .aeroPress, .mokaPot, .siphon, .turkishIbrik, .vietnamesePhin,
             .flashBrew, .batch, .percolator: [.dose, .output, .seconds, .grind, .temperature]
        case .frenchPress, .immersion, .cowboyBoiled: [.dose, .output, .steepSeconds, .grind, .temperature]
        case .coldBrew: [.dose, .output, .steepSeconds, .grind, .dilution]
        case .instant: [.dose, .output, .seconds]
        case .pod: [.output, .seconds]
        case .traditionalMatcha, .shakenMatcha, .matchaLatte, .whiskedHojicha,
             .hojichaLatte, .milkFoam: [.dose, .output, .seconds, .temperature]
        case .steepedHojicha, .westernTea, .gongfuTea, .coldBrewTea, .icedTea,
             .teaLatte: [.dose, .output, .steepSeconds, .temperature]
        case .chaiConcentrate, .syrupSauce: [.dose, .output, .seconds, .temperature]
        case .tonicSoda, .blendedFrozen, .completeDrink: [.output, .seconds]
        case .other: []
        }
    }

    var configuredMetrics: [HomeRecipeMetricConfiguration] {
        metricConfiguration ?? defaultMetrics.map {
            HomeRecipeMetricConfiguration(metric: $0, label: $0.label,
                isVisible: !hiddenFields.contains($0.rawValue))
        }
    }

    var isActionable: Bool {
        ingredients.contains {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.recipe != nil
        } || visibleSteps.contains {
            !$0.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } || fields.contains {
            $0.isVisible && (!$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } || targets.dose != nil || targets.output != nil || targets.ratio != nil
            || targets.seconds != nil || targets.steepSeconds != nil
    }
    var visibleSteps: [HomePreparationStep] { steps.filter { $0.isHidden != true } }
    var hasMeaningfulDraftContent: Bool {
        self != Self.starting(template)
    }
    var validationMessage: String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if sourceVersionID != nil, sourceReuseAllowed == false { return "This source does not permit an editable copy. You can still log a make from the original." }
        guard !clean.isEmpty, clean.count <= 120 else { return "Enter a recipe name of up to 120 characters." }
        guard targets.isValid, servings.isFinite, servings > 0 else { return "Amounts and durations must be positive numbers." }
        guard ingredients.allSatisfy({ $0.amount.map { $0.isFinite && $0 > 0 } ?? true }) else { return "Ingredient amounts must be positive." }
        guard steps.allSatisfy({ step in
            [step.startSeconds, step.waitSeconds, step.waterGrams].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 }
        }) else { return "Step amounts and timing cannot be negative." }
        var cumulativeWater = 0.0
        for step in visibleSteps {
            guard let water = step.waterGrams else { continue }
            if step.waterMode == .cumulative {
                guard water >= cumulativeWater else {
                    return "A ‘pour to this total’ step cannot be lower than the water already added."
                }
                cumulativeWater = water
            } else { cumulativeWater += water }
        }
        guard fields.allSatisfy({ field in
            if field.value.isEmpty { return true }
            switch field.kind {
            case .text: return true
            case .choice: return field.choices.contains(field.value)
            case .number, .duration:
                guard let value = Double(field.value), value.isFinite else { return false }
                return field.kind != .duration || value >= 0
            }
        }) else { return "Check custom numbers, durations, and choices." }
        return nil
    }
    var searchText: String {
        ([name, methodDisplayName, creatorCredit, coffee?.displayName ?? ""] + tags + equipment.map(\.displayName))
            .joined(separator: " ").lowercased()
    }
    var methodDisplayName: String {
        method == .other ? (customMethodName.remoteTrimmedNonEmpty ?? method.title) : method.title
    }
    var summary: String {
        if template == .coffee || template == .preparation {
            return [targets.dose.map { "\(Self.number($0)) g \(method.inputLabel.lowercased())" },
                    targets.resolvedOutput.map { "\(Self.number($0)) \(method.outputUnit) \(method.outputLabel.lowercased())" },
                    targets.seconds.map { "\(Self.number($0)) sec" },
                    targets.steepSeconds.map(Self.durationSummary)]
                .compactMap { $0 }.joined(separator: " · ")
        }
        return [yieldDescription.isEmpty ? "\(Self.number(servings)) serving(s)" : yieldDescription,
                "\(ingredients.count) ingredients"].joined(separator: " · ")
    }
    func cumulativeWater(through index: Int) -> Double? {
        guard visibleSteps.indices.contains(index) else { return nil }
        var total: Double?
        for step in visibleSteps.prefix(index + 1) {
            guard let water = step.waterGrams else { continue }
            total = step.waterMode == .cumulative ? water : (total ?? 0) + water
        }
        return total
    }
    func scaled(by factor: Double) -> Self {
        guard factor.isFinite, factor > 0 else { return self }
        var copy = self
        copy.servings *= factor
        copy.targets.dose = targets.dose.map { $0 * factor }
        copy.targets.output = targets.output.map { $0 * factor }
        copy.ingredients = ingredients.map { var item = $0; item.amount = item.amount.map { $0 * factor }; return item }
        copy.steps = steps.map { var step = $0; step.waterGrams = step.waterGrams.map { $0 * factor }; return step }
        return copy
    }
    static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }
    static func durationSummary(_ seconds: Double) -> String {
        if seconds >= 3600 { return "\(number(seconds / 3600)) hr" }
        if seconds >= 60 { return "\(number(seconds / 60)) min" }
        return "\(number(seconds)) sec"
    }
}

extension HomeRecipeContent {
    private enum CodingKeys: String, CodingKey {
        case name, template, method, customMethodName, targets, ingredients, steps,
             fields, hiddenFields, servings, yieldDescription, sourceURL,
             creatorCredit, sourceVersionID, tags, notes, coffee, equipment,
             legacyDetails, sourceReuseAllowed, metricConfiguration
    }

    /// Additive workspace decoding. An identifier introduced by a newer client
    /// remains editable and is written back verbatim instead of failing the
    /// entire account workspace or collapsing permanently to `other`.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        template = try values.decodeIfPresent(HomeRecipeTemplate.self, forKey: .template) ?? .custom
        let storedMethod = try values.decodeIfPresent(String.self, forKey: .method) ?? HomeBrewMethod.other.rawValue
        method = HomeBrewMethod(rawValue: storedMethod) ?? HomeBrewMethod(storedValue: storedMethod)
        let decodedCustomName = try values.decodeIfPresent(String.self, forKey: .customMethodName) ?? ""
        customMethodName = decodedCustomName.remoteTrimmedNonEmpty
            ?? (method == .other && storedMethod != HomeBrewMethod.other.rawValue ? storedMethod : "")
        targets = try values.decodeIfPresent(HomeRecipeTargets.self, forKey: .targets) ?? HomeRecipeTargets()
        ingredients = try values.decodeIfPresent([HomeRecipeIngredient].self, forKey: .ingredients) ?? []
        steps = try values.decodeIfPresent([HomePreparationStep].self, forKey: .steps) ?? []
        fields = try values.decodeIfPresent([HomeCustomField].self, forKey: .fields) ?? []
        hiddenFields = try values.decodeIfPresent(Set<String>.self, forKey: .hiddenFields) ?? []
        servings = try values.decodeIfPresent(Double.self, forKey: .servings) ?? 1
        yieldDescription = try values.decodeIfPresent(String.self, forKey: .yieldDescription) ?? ""
        sourceURL = try values.decodeIfPresent(String.self, forKey: .sourceURL) ?? ""
        creatorCredit = try values.decodeIfPresent(String.self, forKey: .creatorCredit) ?? ""
        sourceVersionID = try values.decodeIfPresent(UUID.self, forKey: .sourceVersionID)
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
        coffee = try values.decodeIfPresent(CoffeeBagSnapshot.self, forKey: .coffee)
        equipment = try values.decodeIfPresent([EquipmentSnapshot].self, forKey: .equipment) ?? []
        legacyDetails = try values.decodeIfPresent(BrewDetails.self, forKey: .legacyDetails)
        sourceReuseAllowed = try values.decodeIfPresent(Bool.self, forKey: .sourceReuseAllowed)
        metricConfiguration = try values.decodeIfPresent([HomeRecipeMetricConfiguration].self, forKey: .metricConfiguration)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(name, forKey: .name)
        try values.encode(template, forKey: .template)
        let storedMethod = method == .other
            ? (customMethodName.remoteTrimmedNonEmpty ?? method.rawValue)
            : method.rawValue
        try values.encode(storedMethod, forKey: .method)
        try values.encode(customMethodName, forKey: .customMethodName)
        try values.encode(targets, forKey: .targets)
        try values.encode(ingredients, forKey: .ingredients)
        try values.encode(steps, forKey: .steps)
        try values.encode(fields, forKey: .fields)
        try values.encode(hiddenFields, forKey: .hiddenFields)
        try values.encode(servings, forKey: .servings)
        try values.encode(yieldDescription, forKey: .yieldDescription)
        try values.encode(sourceURL, forKey: .sourceURL)
        try values.encode(creatorCredit, forKey: .creatorCredit)
        try values.encodeIfPresent(sourceVersionID, forKey: .sourceVersionID)
        try values.encode(tags, forKey: .tags)
        try values.encode(notes, forKey: .notes)
        try values.encodeIfPresent(coffee, forKey: .coffee)
        try values.encode(equipment, forKey: .equipment)
        try values.encodeIfPresent(legacyDetails, forKey: .legacyDetails)
        try values.encodeIfPresent(sourceReuseAllowed, forKey: .sourceReuseAllowed)
        try values.encodeIfPresent(metricConfiguration, forKey: .metricConfiguration)
    }
}

struct HomeRecipeVersion: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var number = 1
    var createdAt = Date()
    var content: HomeRecipeContent
}

struct HomeRecipeRecord: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var versions: [HomeRecipeVersion]
    var isPinned = false
    var isArchived = false
    var isPostEdition: Bool?
    var editionForDraft: UUID?
    var editionAudience: String?
    var favoriteAttemptID: UUID?
    var nextTimeNote = ""
    var lastUsedAt: Date?
    var current: HomeRecipeVersion? { versions.last }
}

struct HomeAttemptActuals: Codable, Equatable, Sendable {
    var dose: Double?
    var output: Double?
    var seconds: Double?
    var temperature: Double?
    var grind = ""
    var batchMilliliters: Double?
    var servingMilliliters: Double?
    var dilution = ""
    /// Actual values for recipe-defined fields. Missing entries remain unknown.
    var customFields: [HomeCustomField] = []
}

extension HomeAttemptActuals {
    private enum CodingKeys: String, CodingKey {
        case dose, output, seconds, temperature, grind, batchMilliliters,
             servingMilliliters, dilution, customFields
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        dose = try values.decodeIfPresent(Double.self, forKey: .dose)
        output = try values.decodeIfPresent(Double.self, forKey: .output)
        seconds = try values.decodeIfPresent(Double.self, forKey: .seconds)
        temperature = try values.decodeIfPresent(Double.self, forKey: .temperature)
        grind = try values.decodeIfPresent(String.self, forKey: .grind) ?? ""
        batchMilliliters = try values.decodeIfPresent(Double.self, forKey: .batchMilliliters)
        servingMilliliters = try values.decodeIfPresent(Double.self, forKey: .servingMilliliters)
        dilution = try values.decodeIfPresent(String.self, forKey: .dilution) ?? ""
        customFields = try values.decodeIfPresent([HomeCustomField].self, forKey: .customFields) ?? []
    }
}

/// Targets are frozen context; absent actuals are always unknown.
struct HomeAttemptRecord: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var createdAt = Date()
    var name = ""
    var recipe: HomeRecipeReference?
    var targets: HomeRecipeContent?
    var preparation: HomeRecipeContent?
    var actuals = HomeAttemptActuals()
    var rating: Double?
    var manualRating: Double?
    var ratingCriteria: [SipRatingCriterionSnapshot] = []
    var sensorySnapshot: SipSensorySnapshot?
    var reaction = ""
    var caption: String?
    var privateNote = ""
    var nextTimeNote = ""
    var makeAgain: HomeMakeAgain?
    var batchID: UUID?
    var batchSourceAttemptID: UUID?
    var componentBatches: [UUID: UUID]?
    var photoNames: [String] = []
    var coverPhoto: String?
    var savedAt: Date?
    var publicationDraftID: UUID?
    var publicationStatus: HomePublicationStatus?

    var resolvedRating: Double? {
        SipRatingCriterionSnapshot.weightedSuggestion(for: ratingCriteria) ?? rating ?? manualRating
    }

    /// The setup chosen for this make, never a substitute for recorded actuals.
    var plannedTargets: HomeRecipeTargets? { (preparation ?? targets)?.targets }
    var hasMeaningfulDraftContent: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || recipe != nil
            || preparation != nil || actuals != HomeAttemptActuals() || rating != nil
            || manualRating != nil || !ratingCriteria.isEmpty || sensorySnapshot != nil
            || !reaction.isEmpty || !privateNote.isEmpty || !nextTimeNote.isEmpty
            || makeAgain != nil || !photoNames.isEmpty || batchSourceAttemptID != nil
    }

    static func fresh(from recipe: HomeRecipeRecord?, setup: HomeRecipeContent? = nil) -> Self {
        let version = recipe?.current
        return Self(name: setup?.name ?? version?.content.name ?? "",
                    recipe: recipe.flatMap { record in version.map { HomeRecipeReference(recipeID: record.id, versionID: $0.id) } },
                    targets: version?.content, preparation: setup ?? version?.content)
    }
    var recipeCandidate: HomeRecipeContent {
        var content = preparation ?? HomeRecipeContent()
        content.name = name
        if let dose = actuals.dose { content.targets.dose = dose }
        if let output = actuals.output { content.targets.output = output; content.targets.calculation = .output }
        if let seconds = actuals.seconds { content.targets.seconds = seconds }
        if let temperature = actuals.temperature { content.targets.temperature = temperature }
        if !actuals.grind.isEmpty { content.targets.grind = actuals.grind }
        return content
    }
}

extension HomeAttemptRecord {
    private enum CodingKeys: String, CodingKey {
        case id, createdAt, name, recipe, targets, preparation, actuals, rating,
             manualRating, ratingCriteria, sensorySnapshot, reaction, caption, privateNote,
             nextTimeNote, makeAgain, batchID, batchSourceAttemptID, componentBatches, photoNames, coverPhoto,
             savedAt, publicationDraftID, publicationStatus
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        recipe = try values.decodeIfPresent(HomeRecipeReference.self, forKey: .recipe)
        targets = try values.decodeIfPresent(HomeRecipeContent.self, forKey: .targets)
        preparation = try values.decodeIfPresent(HomeRecipeContent.self, forKey: .preparation)
        actuals = try values.decodeIfPresent(HomeAttemptActuals.self, forKey: .actuals) ?? HomeAttemptActuals()
        rating = try values.decodeIfPresent(Double.self, forKey: .rating)
        manualRating = try values.decodeIfPresent(Double.self, forKey: .manualRating)
        ratingCriteria = try values.decodeIfPresent([SipRatingCriterionSnapshot].self, forKey: .ratingCriteria) ?? []
        sensorySnapshot = try values.decodeIfPresent(SipSensorySnapshot.self, forKey: .sensorySnapshot)
        reaction = try values.decodeIfPresent(String.self, forKey: .reaction) ?? ""
        caption = try values.decodeIfPresent(String.self, forKey: .caption)
        privateNote = try values.decodeIfPresent(String.self, forKey: .privateNote) ?? ""
        nextTimeNote = try values.decodeIfPresent(String.self, forKey: .nextTimeNote) ?? ""
        makeAgain = try values.decodeIfPresent(HomeMakeAgain.self, forKey: .makeAgain)
        batchID = try values.decodeIfPresent(UUID.self, forKey: .batchID)
        batchSourceAttemptID = try values.decodeIfPresent(UUID.self, forKey: .batchSourceAttemptID)
        componentBatches = try values.decodeIfPresent([UUID: UUID].self, forKey: .componentBatches)
        coverPhoto = try values.decodeIfPresent(String.self, forKey: .coverPhoto)
        photoNames = try values.decodeIfPresent([String].self, forKey: .photoNames) ?? []
        savedAt = try values.decodeIfPresent(Date.self, forKey: .savedAt)
        publicationDraftID = try values.decodeIfPresent(UUID.self, forKey: .publicationDraftID)
        publicationStatus = try values.decodeIfPresent(HomePublicationStatus.self, forKey: .publicationStatus)
    }
}

enum HomePublicationStatus: String, Codable, Equatable, Sendable {
    case draft, posting, published, failed
}

enum HomePreparationPhase: String, Codable, Equatable, Sendable {
    case ready, preparing, awaitingReflection, saved, discarded
}

struct HomePreparationSession: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var attempt: HomeAttemptRecord
    var startedAt = Date()
    var stepIndex = 0
    var completedIngredientIDs: Set<UUID> = []
    var preparedRecipeIDs: Set<UUID> = []
    /// Key readiness by immutable version, not identity: two linked versions can
    /// have different preparation. Optional for decoding earlier workspaces.
    var linkedPreparations: [HomeLinkedPreparationProgress]?
    var reminderEnabled = false
    var phase: HomePreparationPhase?
    var preparationCompletedAt: Date?
    var readyAtOverride: Date?
    var finishedAt: Date?
    var timerStartedAt: Date?
    var currentPhase: HomePreparationPhase {
        if let phase { return phase }
        if finishedAt != nil { return .saved }
        return .preparing
    }
    var readyAt: Date? {
        readyAtOverride ?? attempt.preparation?.targets.steepSeconds.map { startedAt.addingTimeInterval($0) }
    }
    func elapsed(at date: Date) -> TimeInterval {
        max(0, (preparationCompletedAt ?? finishedAt ?? date).timeIntervalSince(startedAt))
    }
}

struct HomeLinkedPreparationProgress: Identifiable, Codable, Equatable, Sendable {
    var reference: HomeRecipeReference
    var stepIndex = 0
    var startedAt: Date?
    var completedAt: Date?
    var id: UUID { reference.versionID }
}

struct HomeRecipeEditorDraft: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var recipeID: UUID?
    var baseVersionID: UUID?
    var content = HomeRecipeContent()
}

struct HomeRecipeWorkspace: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var collection: RecipeCollection?
    var recipes: [HomeRecipeRecord] = []
    var attempts: [HomeAttemptRecord] = []
    var sessions: [HomePreparationSession] = []
    var recipeDrafts: [HomeRecipeEditorDraft] = []
    var attemptDrafts: [HomeAttemptRecord] = []
    var remoteRevision = 0
    var pendingOperationID: UUID?
    var savedReferences: [HomeSavedRecipeReference]?
    /// Conflicting local versions remain readable as historical evidence. They
    /// are not silently renumbered or offered as publishable canonical versions.
    var retainedVersions: [HomeRetainedRecipeVersion]?
    var preparationConflicts: [HomePreparationSession]?
    var attemptConflicts: [HomeAttemptRecord]?

    func version(_ reference: HomeRecipeReference) -> HomeRecipeVersion? {
        recipes.first { $0.id == reference.recipeID }?.versions.first { $0.id == reference.versionID }
            ?? retainedVersions?.first { $0.reference == reference }?.version
    }
    var usuals: [HomeRecipeRecord] {
        recipes.filter { !$0.isArchived && ($0.isPinned || $0.lastUsedAt != nil) }.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast)
        }
    }
    func wouldCreateCycle(recipeID: UUID, content: HomeRecipeContent) -> Bool {
        func visit(_ reference: HomeRecipeReference, seen: Set<HomeRecipeReference>) -> Bool {
            if reference.recipeID == recipeID { return true }
            if seen.contains(reference) { return false }
            let next = seen.union([reference])
            return version(reference)?.content.ingredients.compactMap(\.recipe)
                .contains { visit($0, seen: next) } ?? false
        }
        return content.ingredients.compactMap(\.recipe).contains { visit($0, seen: []) }
    }
}

struct HomeRetainedRecipeVersion: Codable, Equatable, Sendable {
    var reference: HomeRecipeReference
    var version: HomeRecipeVersion
}

extension HomeRecipeWorkspace {
    /// Remote canonical versions win only after explicit reconciliation. Local
    /// variants, independent makes and unfinished work remain recoverable.
    func reconciling(local: HomeRecipeWorkspace) -> HomeRecipeWorkspace {
        var merged = self
        if let localCollection = local.collection {
            merged.collection = library.merging(localCollection)
        }
        var retained = retainedVersions ?? []
        for saved in local.retainedVersions ?? [] where !retained.contains(where: { $0.reference == saved.reference }) {
            retained.append(saved)
        }
        for recipe in local.recipes {
            guard let remote = recipes.first(where: { $0.id == recipe.id }) else {
                merged.recipes.append(recipe)
                continue
            }
            for version in recipe.versions where !remote.versions.contains(where: { $0.id == version.id }) {
                let reference = HomeRecipeReference(recipeID: recipe.id, versionID: version.id)
                if !retained.contains(where: { $0.reference == reference }) {
                    retained.append(HomeRetainedRecipeVersion(reference: reference, version: version))
                }
            }
            if let current = recipe.current, current.id != remote.current?.id,
               !remote.versions.contains(where: { $0.id == current.id }) {
                if !merged.recipeDrafts.contains(where: { $0.id == current.id }) {
                    merged.recipeDrafts.append(HomeRecipeEditorDraft(id: current.id, recipeID: recipe.id,
                        baseVersionID: remote.current?.id, content: current.content))
                }
            }
        }
        // A new local recipe may depend on a version displaced by the remote
        // edit. Keep the whole recipe as history and a draft, not an invalid
        // canonical graph that would permanently block synchronization.
        var removedDependency = true
        while removedDependency {
            removedDependency = false
            for recipe in merged.recipes where !recipes.contains(where: { $0.id == recipe.id }) {
                let unavailable = recipe.versions.contains { version in
                    version.content.ingredients.compactMap(\.recipe).contains { reference in
                        !merged.recipes.contains { $0.id == reference.recipeID && $0.versions.contains { $0.id == reference.versionID } }
                    }
                }
                guard unavailable else { continue }
                for version in recipe.versions {
                    let reference = HomeRecipeReference(recipeID: recipe.id, versionID: version.id)
                    if !retained.contains(where: { $0.reference == reference }) {
                        retained.append(HomeRetainedRecipeVersion(reference: reference, version: version))
                    }
                }
                if let current = recipe.current, !merged.recipeDrafts.contains(where: { $0.id == current.id }) {
                    merged.recipeDrafts.append(HomeRecipeEditorDraft(id: current.id, content: current.content))
                }
                merged.recipes.removeAll { $0.id == recipe.id }
                removedDependency = true
            }
        }
        merged.retainedVersions = retained
        merged.attempts += local.attempts.filter { item in !merged.attempts.contains { $0.id == item.id } }
        var attemptConflicts = merged.attemptConflicts ?? []
        for attempt in (local.attemptConflicts ?? []) + local.attempts {
            if let remote = merged.attempts.first(where: { $0.id == attempt.id }), remote != attempt,
               !attemptConflicts.contains(where: { $0.id == attempt.id }) {
                attemptConflicts.append(attempt)
            }
        }
        merged.attemptConflicts = attemptConflicts
        for draft in local.recipeDrafts {
            if let remote = merged.recipeDrafts.first(where: { $0.id == draft.id }) {
                if remote != draft, !merged.recipeDrafts.contains(where: { $0.content == draft.content && $0.recipeID == draft.recipeID && $0.baseVersionID == draft.baseVersionID }) {
                    var recovered = draft
                    recovered.id = UUID()
                    merged.recipeDrafts.append(recovered)
                }
            } else { merged.recipeDrafts.append(draft) }
        }
        for draft in local.attemptDrafts {
            if let remote = merged.attemptDrafts.first(where: { $0.id == draft.id })
                ?? merged.attempts.first(where: { $0.id == draft.id }) {
                if remote != draft {
                    var recovered = draft
                    recovered.id = UUID()
                    recovered.publicationDraftID = nil
                    let alreadyRecovered = merged.attemptDrafts.contains { candidate in
                        var normalized = candidate
                        normalized.id = recovered.id
                        normalized.publicationDraftID = nil
                        return normalized == recovered
                    }
                    if !alreadyRecovered { merged.attemptDrafts.append(recovered) }
                }
            } else { merged.attemptDrafts.append(draft) }
        }
        var progressConflicts = merged.preparationConflicts ?? []
        for session in (local.preparationConflicts ?? []) + local.sessions {
            if let remote = merged.sessions.first(where: { $0.id == session.id }), remote != session,
               !progressConflicts.contains(where: { $0.id == session.id }) {
                progressConflicts.append(session)
            }
        }
        merged.preparationConflicts = progressConflicts
        merged.sessions += local.sessions.filter { item in !merged.sessions.contains { $0.id == item.id } }
        merged.savedReferences = (savedReferences ?? []) + (local.savedReferences ?? []).filter { item in
            !(savedReferences ?? []).contains { $0.id == item.id }
        }
        merged.pendingOperationID = UUID()
        return merged
    }
}

enum HomeRecipeWorkspaceError: LocalizedError {
    case invalid(String), conflict, unavailableReference, corruptData
    var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .conflict: return "This recipe library changed on another device. Your edits are safe. Review both copies before continuing."
        case .unavailableReference: return "A linked recipe version is unavailable. Choose another recipe or remove the link."
        case .corruptData: return "Your Home library could not be read. The original file has been preserved."
        }
    }
}
