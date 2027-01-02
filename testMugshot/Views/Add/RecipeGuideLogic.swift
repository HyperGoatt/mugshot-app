import Foundation

enum RecipeGuideLogic {
    static func visible(_ items: [HomeRecipeIngredient], step: HomePreparationStep) -> [HomeRecipeIngredient] {
        if let ids = step.ingredientIDs, !ids.isEmpty {
            let matching = items.filter { ids.contains($0.id) }
            if !matching.isEmpty { return matching }
        }
        return visible(items, for: step.instruction)
    }

    // A mention helps us focus on the current step. Unclear prose still gets the full list.
    static func visible(_ items: [HomeRecipeIngredient], for instruction: String) -> [HomeRecipeIngredient] {
        let words = Set(instruction.ingredientKey.split { !$0.isLetter })
        if !words.isDisjoint(with: ["everything", "remaining", "ingredients", "all"]) { return items }
        let matches = items.filter { item in
            let names = item.name.ingredientKey.split { !$0.isLetter }
            return names.contains { $0.count >= 3 && words.contains($0) }
        }
        return matches.isEmpty ? items : matches
    }

    static func duration(_ step: HomePreparationStep) -> TimeInterval? {
        if let wait = step.waitSeconds, wait.isFinite, wait > 0 { return wait }
        // Only interpret one unambiguous wait. Never treat a quantity, range or pour timestamp as a duration.
        let fields = step.instruction.recipeGroups(#"^[^\d]*?\b(?:for|steep|wait|rest|bloom|simmer|whisk)\s+(\d{1,5})\s*(seconds?|secs?|minutes?|mins?|hours?|hrs?)\b[^\d]*$"#)
        guard fields.count == 2, let amount = Double(fields[0]), amount > 0 else { return nil }
        switch fields[1].lowercased().first {
        case "h": return amount * 3600
        case "m": return amount * 60
        default: return amount
        }
    }

    static func clock(start: Date?, duration: Double?, now: Date) -> String {
        let elapsed = max(0, start.map { now.timeIntervalSince($0) } ?? 0)
        let seconds = duration.map { ceil($0 - elapsed) } ?? floor(elapsed)
        if duration != nil, seconds <= 0 { return "Time’s up" }
        guard seconds.isFinite, seconds < Double(Int.max) else { return "—" }
        let n = Int(seconds)
        let minutes = String(format: "%02d:%02d", n / 60 % 60, n % 60)
        return n >= 3600 ? "\(n / 3600):\(minutes)" : minutes
    }

    static func batchDraft(_ previous: HomeBatch?, for reference: HomeRecipeReference,
                           content: HomeRecipeContent, step: Int?, logging: Bool) -> HomeBatch? {
        var draft = previous ?? HomeBatch(recipe: reference, content: content)
        guard draft.recipe == reference, draft.savedAt == nil, content.template == .component else { return nil }
        draft.content = content
        if let step {
            guard content.visibleSteps.indices.contains(step) else { return nil }
            if draft.stepIndex != step { draft.timerStartedAt = nil }
            draft.stepIndex = step
        }
        if logging { draft.timerStartedAt = nil }
        draft.logging = logging
        return draft
    }

    static func canSelect(_ reference: HomeRecipeReference, in ingredients: [HomeRecipeIngredient]) -> Bool {
        let versions = ingredients.compactMap(\.recipe).filter { $0.recipeID == reference.recipeID }
        return !versions.isEmpty && versions.allSatisfy { $0 == reference }
    }

    static func checked(_ selection: [UUID: UUID]?, in ingredients: [HomeRecipeIngredient],
                        batches: [HomeBatch]) -> [UUID: UUID]? {
        guard let selection, !selection.isEmpty else { return nil }
        let valid = selection.filter { component, id in
            guard let saved = batches.first(where: { $0.id == id && $0.savedAt != nil }),
                  saved.recipe.recipeID == component else { return false }
            return canSelect(saved.recipe, in: ingredients)
        }
        return valid.isEmpty ? nil : valid
    }

    static func checked(_ selection: [UUID: UUID]?, in cup: HomeRecipeContent,
                        workspace: HomeRecipeWorkspace) -> [UUID: UUID]? {
        guard let selection, !selection.isEmpty else { return nil }
        return checked(selection, in: cup.ingredients, batches: selection.keys.flatMap { workspace.batches(for: $0) })
    }
}
