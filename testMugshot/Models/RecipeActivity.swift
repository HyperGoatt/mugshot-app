import Foundation

struct RecipeFolder: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var members: [UUID] = []
}

/// Private preparation history, separate from rated drinks and the publication queue.
struct HomeBatch: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var recipe: HomeRecipeReference
    var content: HomeRecipeContent
    var createdAt: Date = .now
    var yield = ""
    var note = ""
    var photoName: String?
    var stepIndex = 0
    var timerStartedAt: Date?
    var savedAt: Date?
    var logging: Bool?
}

extension HomeRecipeWorkspace {
    func cups(for id: UUID) -> [HomeAttemptRecord] {
        attempts.filter { $0.savedAt != nil && $0.recipe?.recipeID == id }
            .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    var usualCup: HomeAttemptRecord? {
        if let id = library.pin?.attempt, let saved = attempts.first(where: { $0.id == id && $0.savedAt != nil }) {
            return saved
        }
        if let id = library.pin?.recipe, let pinned = record(id), !pinned.isComponent, !pinned.isArchived {
            var fresh = HomeAttemptRecord.fresh(from: pinned)
            fresh.id = id
            return fresh
        }
        return homeShortcuts.first
    }

    func batches(for id: UUID) -> [HomeBatch] {
        library.batches.filter { $0.recipe.recipeID == id && $0.savedAt != nil }
            .sorted { ($0.savedAt ?? $0.createdAt) > ($1.savedAt ?? $1.createdAt) }
    }

    func batchDraft(for id: UUID) -> HomeBatch? {
        library.batches.first { $0.recipe.recipeID == id && $0.savedAt == nil }
    }

    func validateBatchSelection(for attempt: HomeAttemptRecord) throws {
        guard let selected = attempt.componentBatches else { return }
        for (component, batch) in selected {
            let references = attempt.preparation?.ingredients.compactMap(\.recipe)
                .filter { $0.recipeID == component } ?? []
            guard let reference = references.first, references.allSatisfy({ $0 == reference }),
                  library.batches.contains(where: { $0.id == batch && $0.savedAt != nil && $0.recipe == reference }) else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
        }
    }
}

extension HomeAttemptRecord {
    /// Offer one reversible edit only when a single amount and ingredient can
    /// be resolved. Never write a suggestion to the recipe or apply it on open.
    private var suggestedEdit: (cup: HomeRecipeContent, amount: String)? {
        let note = nextTimeNote.lowercased()
        guard note.count <= 500, note.contains("try ") || note.contains("next time"),
              note.range(of: #"\b(don['’]?t|not|avoid|skip|never|less|more|extra|instead|another|minus|plus|half|double|reduce|increase|by|without|maybe)\b|[/⁄–—+\-¼½¾⅓⅔]"#, options: .regularExpression) == nil,
              note.matches(of: #/\d+(?:[.,]\d+)?/#).count == 1,
              let regex = try? NSRegularExpression(pattern: #"\b(\d+(?:[.,]\d+)?)\s*(ml|g|tsp|tbsp|oz|shots?)\b"#)
        else { return nil }
        let matches = regex.matches(in: note, range: NSRange(note.startIndex..., in: note))
        guard matches.count == 1, let match = matches.first,
              let amountRange = Range(match.range(at: 1), in: note),
              let unitRange = Range(match.range(at: 2), in: note),
              let amount = Double(note[amountRange].replacingOccurrences(of: ",", with: ".")),
              amount > 0, amount.isFinite else { return nil }
        let unit = String(note[unitRange])
        var cup = recipeCandidate
        let viable = cup.ingredients.indices.filter { cup.ingredients[$0].unit.lowercased() == unit }
        let named = viable.filter { index in
            cup.ingredients[index].name.ingredientKey.split(separator: " ").contains { word in
                word.count > 2 && note.ingredientKey.split(whereSeparator: { !$0.isLetter }).contains(word)
            }
        }
        var candidates = named.isEmpty ? viable : named
        if named.isEmpty, candidates.count > 1, let baseline = targets {
            let changed = Set(cup.changedPortions(from: baseline).map(\.id))
            candidates = candidates.filter { changed.contains(cup.ingredients[$0].id) }
        }
        guard candidates.count == 1, let i = candidates.first, let before = cup.ingredients[i].amount,
              before != amount else { return nil }
        cup.ingredients[i].amount = amount
        return (cup, "\(HomeRecipeContent.number(amount)) \(unit)")
    }

    var suggestionLabel: String? { suggestedEdit.map { "Try \($0.amount) today" } }
    var suggestedCup: HomeRecipeContent? { suggestedEdit?.cup }

    func differences(from previous: HomeAttemptRecord) -> [String] {
        let before = previous.recipeCandidate
        let after = recipeCandidate
        var changes: [String] = []
        func measure(_ row: HomeRecipeIngredient) -> String {
            guard let amount = row.amount else { return "To taste" }
            return "\(HomeRecipeContent.number(amount)) \(row.unit)".recipeTrim
        }
        var unmatched = before.ingredients
        for row in after.ingredients {
            let names = unmatched.indices.filter { unmatched[$0].name.ingredientKey == row.name.ingredientKey }
            guard let i = unmatched.firstIndex(where: { $0.id == row.id }) ?? (names.count == 1 ? names.first : nil)
            else { changes.append("Added \(row.name)"); continue }
            let old = unmatched.remove(at: i)
            if old.name.ingredientKey != row.name.ingredientKey {
                changes.append("\(old.name) → \(row.name)")
            } else if old.recipe != row.recipe {
                changes.append("Changed \(row.name)")
            }
            if measure(row) != measure(old) {
                changes.append("\(row.name) · \(measure(old)) → \(measure(row))")
            }
        }
        changes += unmatched.map { "Skipped \($0.name)" }
        func compare(_ label: String, _ old: String?, _ new: String?) {
            if old != new { changes.append("\(label) · \(old ?? "—") → \(new ?? "—")") }
        }
        func compareAmount(_ label: String, _ old: Double?, _ new: Double?) {
            compare(label, old.map(HomeRecipeContent.number), new.map(HomeRecipeContent.number))
        }
        let a = before.targets, b = after.targets
        compare("Method", before.methodDisplayName, after.methodDisplayName)
        compare("Coffee", before.coffee?.name, after.coffee?.name)
        compare("Grind", a.grind.remoteTrimmedNonEmpty, b.grind.remoteTrimmedNonEmpty)
        compareAmount("Dose (g)", a.dose, b.dose)
        compareAmount("Yield (g)", a.resolvedOutput, b.resolvedOutput)
        compareAmount("Time (s)", a.seconds, b.seconds)
        compareAmount("Temperature (°C)", a.temperature, b.temperature)
        if before.equipment != after.equipment { changes.append("Changed equipment") }
        if before.fields != after.fields { changes.append("Changed preparation details") }
        if (componentBatches ?? [:]) != (previous.componentBatches ?? [:]) { changes.append("Changed batch") }
        return changes
    }
}
