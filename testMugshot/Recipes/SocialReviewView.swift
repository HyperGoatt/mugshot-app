#if DEBUG
import SwiftUI

/// Used in the extension and when reopening the same private request in Saved.
struct SocialReviewView: View {
    @State private var ticket: SocialTicket
    let inExtension: Bool
    let save: (SocialTicket) async throws -> SocialTicket
    let close: () -> Void
    var addRecipe: (() -> Void)?
    var findCafe: (() -> Void)?
    @State private var searching = false
    @State private var mayLeave = false
    private enum Receipt: String {
        case existing = "Already saved"
        case pending = "Already in Saved"
        case link = "Link kept in Saved"
        case review = "Ready to review in Saved"
        case queued = "Ready for Mugshot"
        case saved = "Saved"
        case partial = "Check the rest in Saved"
    }
    @State private var receipt: Receipt?
    @State private var problem: String?
    @State private var committing = false
    @State private var write: Task<Void, Never>?
    @State private var showDetails = false
    @State private var assist = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    init(ticket: SocialTicket, inExtension: Bool,
         save: @escaping (SocialTicket) async throws -> SocialTicket, close: @escaping () -> Void,
         addRecipe: (() -> Void)? = nil, findCafe: (() -> Void)? = nil) {
        _ticket = State(initialValue: ticket)
        self.inExtension = inExtension
        self.save = save
        self.close = close
        self.addRecipe = addRecipe
        self.findCafe = findCafe
    }

    private var count: Int { ticket.selectedIDs.count }
    private var noResult: Bool { ticket.findings.isEmpty && ticket.media == nil }
    private var delayed: Bool { ticket.media != nil || (searching && mayLeave && ticket.revision == 0) }
    private var title: String {
        if let receipt { return receipt.rawValue }
        if ticket.isFinished { return "Already saved" }
        if ticket.media == .preview { return "Checking this post" }
        if ticket.media != nil { return "Check this video" }
        if noResult && ticket.unavailable { return "Couldn’t read the video" }
        if noResult {
            if ticket.source.isEmpty { return "No clear match" }
            return ticket.revision > 0 ? "Link saved" : "Save this post"
        }
        return ticket.reviewHeading
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if receipt != nil || ticket.isFinished {
                        confirmation
                    } else if ticket.media == .preview {
                        Text("Open Mugshot to finish checking the post. You’ll find it in Saved.")
                    } else if ticket.media != nil {
                        Text("When you open Mugshot, your iPhone will check the video for recipes and cafes. Only clear results will be saved. You can check the rest in Saved.")
                        if SocialTicket.analysisPilot && ticket.mayRequestAnalysis && ticket.revision == 0 {
                            Toggle("Use OpenAI for this video", isOn: $assist)
                                .accessibilityIdentifier("social.analysis")
                            Text("If you have permission, Mugshot can send up to four frames and short text and speech excerpts to OpenAI through Mugshot’s server. Images can include people and names. Leave this off to check on your iPhone only.")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        Label("The video stays on this iPhone and is removed after the check.", systemImage: "lock")
                            .font(.callout).foregroundStyle(Color.roastBrown)
                    } else if noResult {
                        unavailable
                    } else {
                        if ticket.analysisUnavailable == true {
                            Label("OpenAI couldn’t check this video. These details came from your iPhone.", systemImage: "iphone")
                                .font(.callout)
                        } else if ticket.previewStatus == .found {
                            Label("We found these details in the preview. Check them against the original.", systemImage: "eye")
                                .font(.callout)
                        } else if ticket.findings.incomplete {
                            Label("Part of the post couldn’t be read. Check the details before saving.", systemImage: "exclamationmark.circle")
                                .font(.callout)
                        }
                        if !ticket.completed.isEmpty {
                            Text("\(ticket.completed.count) already saved · Check the rest below.")
                                .font(.callout).foregroundStyle(Color.mugshotSageText)
                        }
                        if !ticket.findings.recipes.isEmpty {
                            section("Recipes", "book.closed")
                            ForEach($ticket.findings.recipes) { $recipe in
                                SocialRecipeCard(recipe: $recipe, excluded: $ticket.excluded,
                                                 reviewed: $ticket.reviewed, showName: ticket.findings.recipes.count > 1 || !ticket.findings.cafes.isEmpty)
                            }
                        }
                        if !ticket.findings.cafes.isEmpty {
                            section("Want to Try", "bookmark")
                            if searching {
                                ProgressView("Checking locations…")
                            } else if ticket.findings.cafes.count > 1 {
                                let included = ticket.findings.cafes.filter { !ticket.excluded.contains($0.id) }
                                let pending = included.filter { $0.chosen == nil }.count
                                let question = pending == 1 ? "1 needs a location" : "\(pending) need locations"
                                Text("\(included.count - pending) selected" + (pending > 0 ? " · " + question : ""))
                                    .font(.callout).foregroundStyle(Color.roastBrown)
                            }
                            ForEach($ticket.findings.cafes) { $cafe in
                                SocialCafeCard(cafe: $cafe, excluded: $ticket.excluded)
                            }
                        }
                        if let addRecipe, ticket.findings.recipes.isEmpty {
                            Button("This is a recipe", action: addRecipe).frame(minHeight: 44)
                        }
                        if let findCafe, ticket.findings.cafes.isEmpty {
                            Button("Find a cafe instead", action: findCafe).frame(minHeight: 44)
                        }
                    }
                }.padding(18).frame(maxWidth: 600, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .background(Color.creamWhite)
            .navigationTitle("Mugshot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: close) {
                        Image(systemName: "xmark")
                    }.accessibilityLabel("Close").accessibilityIdentifier("social.close")
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
            .task { await lookup() }
            .onChange(of: ticket.findings.recipes) { old, current in
                guard current.count > 1 else { return }
                // Preserve each serving's own dose and inclusion switch. An edit
                // to a batch belongs to its single shared definition.
                for recipe in current {
                    guard let previous = old.first(where: { $0.id == recipe.id }) else { continue }
                    for part in recipe.components where !previous.components.contains(part) {
                        for index in current.indices where current[index].id != recipe.id {
                            guard let j = current[index].components.firstIndex(where: { $0.id == part.id }) else { continue }
                            var copy = part
                            copy.included = current[index].components[j].included
                            if copy != current[index].components[j] {
                                ticket.findings.recipes[index].components[j] = copy
                            }
                        }
                    }
                }
            }
            .onDisappear { write?.cancel() }
            .task(id: searching) {
                guard searching else { return }
                do { try await Task.sleep(for: .milliseconds(1_300)) } catch { return }
                mayLeave = true
            }
        }
        .tint(Color.mugshotSageText)
        .foregroundStyle(Color.espressoBrown)
        .preferredColorScheme(.light)
    }

    private func section(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.headline).foregroundStyle(Color.mugshotSageText)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SocialArtwork(cover: ticket.findings.recipes.first?.cover, name: "MugsyPoseGuide")
                    .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ticket.platform).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                    if let name = ticket.findings.recipes.first?.creator, !name.isEmpty {
                        Text(name).font(.callout).foregroundStyle(Color.roastBrown)
                    }
                }
                Spacer()
                if !inExtension, let link = SocialPostLink(ticket.source) {
                    Link("Original", destination: link.url).font(.callout.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
            Text(title).font(.system(.title, design: .serif, weight: .bold))
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("social.title")
        }
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 12) {
            if receipt == .link {
                Label("Find the original under Saved links.", systemImage: "link")
            } else if ticket.isFinished || receipt == .saved || receipt == .existing {
                Label("Saved privately in Mugshot", systemImage: "checkmark.circle.fill")
            } else if inExtension && receipt == .queued {
                Text("When you open Mugshot, it will save these privately.").font(.callout)
                ForEach(ticket.findings.recipes.filter { ticket.selectedIDs.contains($0.id) }) { recipe in
                    Label(recipe.drink.name, systemImage: "book.closed").font(.headline)
                    ForEach(recipe.selected) { component in
                        Label(component.name, systemImage: "drop").font(.subheadline).padding(.leading, 24)
                    }
                }
                ForEach(ticket.findings.cafes.filter { ticket.selectedIDs.contains($0.id) }) { cafe in
                    Label(cafe.chosen?.name ?? cafe.name, systemImage: "bookmark").font(.headline)
                }
                if !ticket.pendingIDs.subtracting(ticket.selectedIDs).isEmpty {
                    Text("You can check the rest in Saved.").font(.callout)
                }
            } else {
                Label("Open Saved in Mugshot to review the details.", systemImage: "tray")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("social.receipt")
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            if ticket.unavailable {
                Text("Try a shorter video or check the original. Nothing was added to your library.")
            } else if ticket.source.isEmpty {
                Text("We couldn’t find a cafe or a drink recipe in this file.")
            } else if ticket.previewStatus == .unavailable {
                Text("The preview didn’t open. Your link is safe in Saved.")
            } else if ticket.previewStatus == .noDetails {
                Text("The preview didn’t show enough to identify a cafe or recipe. Your link is in Saved.")
            } else {
                Text("When you open Mugshot, your iPhone will check the post preview for cafes and recipes. If there’s too little to read, we’ll keep the link in Saved.")
            }
            if ticket.canCheckLink {
                Label("Checking the preview opens a connection to " + ticket.platform + ".", systemImage: "lock")
                    .font(.footnote)
            }
            if addRecipe != nil || findCafe != nil {
                DisclosureGroup("Add details yourself", isExpanded: $showDetails) {
                    if let addRecipe {
                        Button("Add recipe details", action: addRecipe).frame(minHeight: 44)
                            .accessibilityIdentifier("social.addRecipe")
                    }
                    if let findCafe {
                        Button("Find a cafe", action: findCafe).frame(minHeight: 44)
                            .accessibilityIdentifier("social.findCafe")
                    }
                }.frame(minHeight: 44)
            }
        }.foregroundStyle(Color.roastBrown)
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let problem {
                Text(problem).font(.callout).accessibilityIdentifier("social.issue")
            }
            if receipt != nil || ticket.isFinished || ticket.media == .preview || (noResult && !ticket.canCheckLink) {
                Button("Done", action: close).buttonStyle(RecipeActionStyle())
            } else {
                Label("Private · Only you", systemImage: "lock").font(.caption.weight(.medium))
                if noResult {
                    Button(ticket.revision == 0 ? "Save when ready" : "Check preview") { submit(.whenReady) }
                        .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.checkPreview")
                    if ticket.revision == 0 {
                        Button("Keep just the link") { submit(.linkOnly) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.keep")
                    }
                } else if delayed {
                    Button("Save when ready") { submit(.whenReady) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.delayed")
                } else if count > 0 {
                    Button(saveLabel) { submit(.selection) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.save")
                } else if searching {
                    ProgressView("Checking locations…").frame(minHeight: 44)
                } else if !ticket.pendingIDs.isEmpty && ticket.revision == 0 {
                    Button("Keep for review") { submit(.review) }.buttonStyle(RecipeActionStyle(primary: false))
                        .accessibilityIdentifier("social.review")
                } else {
                    Button("Close", action: close).buttonStyle(RecipeActionStyle(primary: false))
                }
            }
        }
        .disabled(committing)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color.creamWhite)
    }

    private var saveLabel: String {
        let recipes = ticket.findings.recipes.filter { ticket.selectedIDs.contains($0.id) }
        if recipes.isEmpty { return count == 1 ? "Save to Want to Try" : "Save \(count) cafes" }
        if recipes.count < count { return count == 2 ? "Save both" : "Save \(count) items" }
        if let first = recipes.first, recipes.count == 1 {
            if first.asComponent { return "Save to Components" }
            if first.selected.count > 1 { return "Save all \(first.selected.count + 1) to Recipes" }
            return first.selected.count == 1 ? "Save both to Recipes" : "Save to Recipes"
        }
        return "Save \(recipes.count) recipes"
    }

    private func lookup() async {
        guard ticket.needsLookup, ticket.revision == 0, !searching else { return }
        searching = true
        defer { searching = false }
        for index in ticket.findings.cafes.indices {
            let clue = ticket.findings.cafes[index]
            guard !Task.isCancelled, !committing, receipt == nil else { return }
            do {
                let hits = try await SocialMapLookup.search(clue.query)
                guard !Task.isCancelled, receipt == nil else { return }
                if ticket.findings.cafes[index] == clue { ticket.findings.cafes[index].resolve(hits) }
            } catch {
                if Task.isCancelled { return }
                problem = "Couldn’t check every location. Choose a place or keep it for review."
                return
            }
        }
        ticket.needsLookup = false
    }

    private func submit(_ action: SocialTicket.Action) {
        guard !committing, receipt == nil else { return }
        var next = ticket
        if action == .whenReady && next.canCheckLink { next.requestPreview() }
        else { next.confirm(action) }
        if SocialTicket.analysisPilot && next.mayRequestAnalysis && assist && action == .whenReady {
            next.requestAnalysis = true
        }
        guard next.action == action else { return }
        committing = true
        write = Task { await persist(next, action: action) }
    }

    private func persist(_ next: SocialTicket, action: SocialTicket.Action) async {
        defer { committing = false }
        do {
            try Task.checkCancellation()
            let accepted = try await save(next)
            if action == .whenReady && accepted.id == next.id {
                close()
                return
            }
            problem = nil
            if accepted.id != next.id {
                receipt = accepted.isFinished ? .existing : .pending
            } else if action == .linkOnly {
                receipt = .link
            } else if inExtension {
                receipt = action == .review ? .review : .queued
            } else {
                receipt = accepted.isFinished ? .saved : .partial
            }
            committing = false
            if inExtension && !voiceOver {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                if !Task.isCancelled { close() }
            }
        } catch {
            problem = "Couldn’t keep this import. Your changes are still here. Try again."
        }
    }
}

private struct SocialArtwork: View {
    let cover: Data?
    let name: String
    var body: some View {
        Group {
            if let cover, let photo = UIImage(data: cover) {
                Image(uiImage: photo).resizable().scaledToFill()
            } else if let path = Bundle.main.path(forResource: name, ofType: "png"),
                      let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(name).resizable().scaledToFit()
            }
        }.clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
    }
}

private struct SocialSelection: View {
    let id: UUID
    let label: String
    @Binding var excluded: Set<UUID>

    var body: some View {
        Button {
            if excluded.contains(id) { excluded.remove(id) } else { excluded.insert(id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: excluded.contains(id) ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(Color.mugshotSageText)
                Text(label).font(.headline).multilineTextAlignment(.leading)
                Spacer()
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(excluded.contains(id) ? "Not selected" : "Selected")
    }
}

private struct SocialRecipeCard: View {
    @Binding var recipe: RecipeImport
    @Binding var excluded: Set<UUID>
    @Binding var reviewed: Set<UUID>
    let showName: Bool
    @State private var expanded: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if showName {
                SocialSelection(id: recipe.id, label: recipe.drink.name, excluded: $excluded)
            }
            if !excluded.contains(recipe.id) {
                HStack {
                    Text("Ingredients & steps").font(.headline)
                    Spacer()
                    NavigationLink {
                        RecipePortionEditor(part: $recipe.drink)
                    } label: {
                        Text("Edit").font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
                    }.accessibilityIdentifier("social.recipe.edit")
                }
                DisclosureGroup(isExpanded: Binding(get: { expanded ?? !recipe.isCompleteForSocialSave },
                                                     set: { expanded = $0 })) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(recipe.drink.items) { ingredient in
                            Text([ingredient.quantity, ingredient.name].filter { !$0.isEmpty }.joined(separator: " "))
                        }
                        if let tools = recipe.drink.tools { Text("Use " + tools.joined(separator: ", ")).font(.callout) }
                        ForEach(Array(recipe.drink.steps.enumerated()), id: \.offset) { index, text in
                            Text("\(index + 1). \(text)")
                        }
                        if let choices = recipe.drink.alternatives {
                            Text("Variations").font(.headline)
                            ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in Text(choice) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    let ingredients = recipe.drink.items.count
                    let steps = recipe.drink.steps.count
                    Text("\(ingredients) \(ingredients == 1 ? "ingredient" : "ingredients") · \(steps) \(steps == 1 ? "step" : "steps")")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.roastBrown)
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("social.amounts")
                ForEach($recipe.components) { $component in
                    HStack(spacing: 8) {
                        SocialArtwork(cover: nil, name: "MugsyPoseTasting")
                            .frame(width: 48, height: 48)
                        NavigationLink {
                            RecipePortionEditor(part: $component)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(component.name).font(.headline).multilineTextAlignment(.leading)
                                let use = recipe.drink.items.first { $0.componentID == component.id }?.quantity ?? ""
                                Text(use.isEmpty ? "Reusable component" : "\(use) in the drink")
                                    .font(.caption).foregroundStyle(Color.roastBrown)
                                if !component.yield.isEmpty {
                                    Text("Makes " + component.yield).font(.caption).foregroundStyle(Color.roastBrown)
                                }
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                        Toggle("Save " + component.name, isOn: $component.included)
                            .labelsHidden().frame(minHeight: 44)
                    }
                    .padding(10).background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 14))
                }
                if !recipe.isCompleteForSocialSave {
                    ForEach(Array(recipe.warnings.enumerated()), id: \.offset) { _, warning in
                        Text(warning).font(.callout).foregroundStyle(Color.roastBrown)
                    }
                    Button {
                        if reviewed.contains(recipe.id) { reviewed.remove(recipe.id) }
                        else { reviewed.insert(recipe.id) }
                    } label: {
                        Label("I checked these details", systemImage: reviewed.contains(recipe.id) ? "checkmark.circle.fill" : "circle")
                            .frame(minHeight: 44)
                    }.disabled(!recipe.canSave)
                }
            }
        }
        .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .onChange(of: recipe.drink) { _, _ in reviewed.remove(recipe.id) }
        .onChange(of: recipe.components) { _, _ in reviewed.remove(recipe.id) }
    }
}

private struct SocialCafeCard: View {
    @Binding var cafe: SocialCafe
    @Binding var excluded: Set<UUID>
    @State private var editing = false
    @State private var search = ""
    @State private var looking = false
    @State private var message: String?
    @State private var request: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if cafe.chosen != nil {
                SocialSelection(id: cafe.id, label: cafe.chosen?.name ?? cafe.name, excluded: $excluded)
            } else {
                Text(cafe.name).font(.headline)
                Text("Needs a location").font(.caption.bold()).foregroundStyle(Color.roastBrown)
            }
            Text(cafe.chosen?.address ?? [cafe.area, cafe.city].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.subheadline).foregroundStyle(Color.roastBrown)
            if !cafe.tip.isEmpty {
                Label(cafe.tip, systemImage: "cup.and.saucer").font(.callout).foregroundStyle(Color.roastBrown)
            }
            if cafe.chosen == nil || editing {
                ForEach(cafe.choices) { choice in
                    Button {
                        cafe.choose(choice)
                        excluded.remove(cafe.id)
                        editing = false
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(choice.name).font(.callout.bold())
                            Text(choice.address).font(.footnote).foregroundStyle(Color.roastBrown)
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.multilineTextAlignment(.leading).accessibilityIdentifier("social.placeOption")
                }
            }
            if editing {
                HStack {
                    TextField("Cafe and city", text: $search)
                        .submitLabel(.search).onSubmit(find)
                    Button("Search", action: find).frame(minHeight: 44).disabled(looking)
                }.padding(.horizontal, 10).background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 12))
                if looking { ProgressView("Looking up the address…") }
                if let message { Text(message).font(.footnote) }
            } else {
                Button(cafe.chosen == nil ? "Find a location" : "Change place") {
                    search = cafe.query
                    editing = true
                }.frame(minHeight: 44)
            }
            if cafe.chosen == nil {
                Button(excluded.contains(cafe.id) ? "Include for review" : "Skip this cafe") {
                    if excluded.contains(cafe.id) { excluded.remove(cafe.id) } else { excluded.insert(cafe.id) }
                }.frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .onAppear { if cafe.name == "Choose a cafe" && cafe.choices.isEmpty { editing = true } }
        .onDisappear { request?.cancel() }
    }

    private func find() {
        let clue = search
        guard !clue.recipeTrim.isEmpty else { return }
        looking = true
        request?.cancel()
        request = Task {
            do {
                let places = try await SocialMapLookup.search(clue)
                try Task.checkCancellation()
                cafe.choices = places
                cafe.selectedID = nil
                message = places.isEmpty ? "No match yet. Try a street or neighborhood." : nil
            } catch {
                guard !Task.isCancelled else { return }
                message = "Apple Maps couldn’t check that location. Try again."
            }
            looking = false
        }
    }
}

#endif
