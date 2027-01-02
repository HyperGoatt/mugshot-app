#if DEBUG
import SwiftUI

/// Source recommendations stay private and separate from the user's note.
struct SocialCafeAttribution: View {
    let cafe: Cafe
    let owner: LocalAccountScope
    @ObservedObject private var center = SocialImportCenter.shared

    var body: some View {
        if center.owner == owner, let place = cafe.appleMapsPlaceID {
            ForEach(center.tickets.filter { $0.owner == owner.defaultsComponent }) { ticket in
                if let match = ticket.cafeSources.first(where: { $0.placeID == place }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Saved from " + ticket.platform, systemImage: "lock").font(.subheadline.bold())
                        if !match.tip.isEmpty { Text(match.tip).font(.callout) }
                        if let link = SocialPostLink(ticket.source) {
                            Link(destination: link.url) {
                                Label("View original", systemImage: "arrow.up.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.mugshotSageText)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
}

struct SocialImportsRow: View {
    let owner: LocalAccountScope
    var includeLinks = true
    let open: () -> Void
    @ObservedObject private var center = SocialImportCenter.shared

    var body: some View {
        let review = center.tickets.filter { $0.importSection == .review }.count
        let running = center.tickets.filter { $0.importSection == .processing }.count
        let links = center.tickets.filter { $0.importSection == .links }.count
        if center.owner == owner, review > 0 || running > 0 || (includeLinks && !center.tickets.isEmpty) || center.issue != nil {
            Button(action: open) {
                HStack(spacing: 10) {
                    if center.processing.isEmpty {
                        Image(systemName: review > 0 ? "tray" : "link").frame(width: 26)
                    } else { ProgressView().frame(width: 26) }
                    VStack(alignment: .leading, spacing: 3) {
                        if running > 0 { Text("Imports · \(running) processing") }
                        else if review > 0 { Text("To review · \(review)") }
                        else if center.issue != nil { Text("Check shared posts") }
                        else if links > 0 { Text("Saved links · \(links)") }
                        else { Text("Imports") }
                        if let issue = center.issue { Text(issue).font(.footnote.weight(.regular)) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.callout)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.espressoBrown)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 48)
                .background(Color.mugshotMint.opacity(0.32), in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain).accessibilityIdentifier("social.inbox")
            .padding(.bottom, 10)
        }
    }
}

extension SocialTicket {
    enum Section: String, CaseIterable {
        case processing = "Processing", review = "To review", recent = "Recently saved", links = "Saved links"
    }

    var deliveryTitle: String? {
        let saved = Set(completed.values).count
        guard saved > 0 else { return nil }
        if !pendingIDs.isEmpty {
            let questions = pendingIDs.count
            return "\(saved) saved · \(questions) " + (questions == 1 ? "needs review" : "need review")
        }
        guard isFinished, savedItems.count == saved else { return nil }
        if savedItems.allSatisfy({ $0.kind == .cafe }) { return "Added to Want to Try" }
        let drinks = savedItems.filter { $0.kind == .drink }.count
        let parts = savedItems.reduce(0) { $0 + $1.parts.count + ($1.kind == .component ? 1 : 0) }
        if saved == 1 && drinks == 1 && parts > 0 {
            return "Saved 1 drink and \(parts) " + (parts == 1 ? "component" : "components")
        }
        if saved == 1 { return drinks == 1 ? "Saved to Recipes" : "Saved to Components" }
        return "\(saved) saved"
    }

    var importSection: Section {
        if processingImport { return .processing }
        if isFinished { return .recent }
        if action == .linkOnly { return .links }
        return .review
    }
}

struct SocialImportsView: View {
    let owner: LocalAccountScope
    var openRecipe: ((UUID) -> Void)?
    @State private var openCafe: Cafe?
    @State private var choosingMode = false
    @ObservedObject var center = SocialImportCenter.shared
    @ObservedObject private var data = DataManager.shared
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var review: SocialTicket?
    @State private var removing: SocialTicket?
    @State private var issue: String?
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                if center.owner == owner {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let issue = center.issue {
                            VStack(alignment: .leading) {
                                Label(issue, systemImage: "exclamationmark.circle").font(.callout)
                                Button("Try again") { center.refresh() }.frame(minHeight: 44)
                            }
                        }
                        if owner.userID != nil && SocialTicket.analysisPilot {
                            importSettings
                        }
                        section(.processing)
                        section(.review)
                        source
                        section(.recent)
                        section(.links)
                    }
                    .frame(maxWidth: 640).padding(18)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationTitle("Imports").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("social.inboxClose")
                }
            }
        }
        .foregroundStyle(Color.espressoBrown).tint(Color.mugshotSageText).preferredColorScheme(.light)
        .onChange(of: center.owner) { _, active in if active != owner { review = nil; openCafe = nil; dismiss() } }
        .sheet(item: $openCafe) { cafe in
            if center.owner == owner { CafeDetailView(cafe: cafe, dataManager: data) }
        }
        .sheet(item: $review) { item in
            if center.owner == owner {
                SocialAppReview(ticket: item, center: center) { review = nil }
            }
        }
        .confirmationDialog(removing?.isFinished == true ? "Remove this post and its tips from history?" :
                            (removing?.action == .linkOnly ? "Remove this link?" : "Discard unfinished items?"),
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { item in
            Button("Remove", role: .destructive) {
                do { try center.discard(item) }
                catch { issue = "The post has changed. Please try again."; center.refresh() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            if item.isFinished {
                Text("Removing this post also removes its automatic cover. You’ll keep your saved recipes, cafes and any photos you chose.")
            } else {
                Text("Everything already saved to Recipes and Want to Try stays there.")
            }
        }
    }

    private func adaptiveRow<Content: View>(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: spacing))
        return layout { content() }
    }

    private var importSettings: some View {
        let enabled = center.preference.version != nil
        let first = !enabled && !center.preference.choseDevice
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.default) { choosingMode.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: enabled ? "sparkles" : "iphone")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(first ? "How should Mugshot read posts?" : (enabled ? "Enhanced imports" : "On this iPhone"))
                            .font(.headline)
                        Text(first ? "Choose once for future shares" : "Private · Change anytime").font(.caption)
                    }
                    Spacer()
                    if !first { Image(systemName: choosingMode ? "chevron.up" : "chevron.down") }
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(first).accessibilityIdentifier("social.importSettings")
            if first || choosingMode {
                Text("This iPhone can read posts on its own. With enhanced imports, Mugshot can send selected text and up to four images to Supabase and OpenAI as soon as you share a new post. Images may show people or personal details. The original video and audio stay on this device.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
                Text("Mugshot removes temporary evidence after processing or within 24 hours on the server. OpenAI’s data policies apply.")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
                if let controls = URL(string: "https://platform.openai.com/docs/guides/your-data") {
                    Link("OpenAI data controls", destination: controls).font(.footnote.weight(.semibold))
                }
                Text("With either option, an automatic cover stays on this iPhone until you replace it, hide it or remove the post from Imports. Automatic covers don’t sync or appear in backups, posts or collages.")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
                if center.changingPreference {
                    ProgressView("Updating your choice…")
                } else {
                    if !enabled && center.preference.revoking == nil {
                        Button("Allow enhanced imports") { changeMode(true) }
                            .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.allowEnhanced")
                    }
                    Button(enabled ? "Switch to this iPhone only" : "On this iPhone") { changeMode(false) }
                        .buttonStyle(RecipeActionStyle(primary: false)).accessibilityIdentifier("social.deviceOnly")
                }
            }
            if let issue = center.assistIssue { Text(issue).font(.footnote).foregroundStyle(Color.roastBrown) }
        }
        .multilineTextAlignment(.leading)
        .padding(16).background(Color.mugshotMint.opacity(0.25), in: RoundedRectangle(cornerRadius: 18))
    }

    private func changeMode(_ enabled: Bool) {
        Task {
            guard center.owner == owner else { return }
            await center.chooseEnhanced(enabled)
            if center.assistIssue == nil { choosingMode = false }
        }
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 12) {
            if center.tickets.isEmpty {
                HStack(spacing: 14) {
                    Image("MugsyPoseGuide").resizable().scaledToFit().frame(width: 74, height: 74)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Import a post").mugshotDisplay(size: 24)
                        Text("In TikTok or Instagram, tap Share and choose Mugshot. You can also paste a post here.")
                            .font(.callout).foregroundStyle(Color.roastBrown)
                    }
                }
            }
            adaptiveRow {
                TextField("Post link", text: $text, axis: .vertical)
                    .lineLimit(1...5).focused($inputFocused)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.go).onSubmit(read)
                    .accessibilityLabel("Link or link with caption")
                    .accessibilityIdentifier("social.paste")
                if text.isEmpty {
                    PasteButton(payloadType: String.self) { values in
                        if let first = values.first { text = first; read() }
                    }.buttonBorderShape(.capsule)
                } else {
                    Button("Check", action: read).font(.headline).frame(minHeight: 44)
                        .accessibilityIdentifier("social.check")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 56)
            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.mugshotLine))
            if let issue { Text(issue).font(.callout).accessibilityIdentifier("social.pasteIssue") }
            if center.tickets.isEmpty {
                Label("Only you can see these imports. Mugshot may keep a small cover on this iPhone for a saved cafe or recipe.", systemImage: "lock").font(.footnote)
                    .foregroundStyle(Color.roastBrown)
            }
        }
    }

    private func read() {
        let input = SocialShareInput.pasted(text)
        guard let source = input.link?.url.absoluteString, !input.observation.multipleLinks else {
            issue = "Enter one TikTok or Instagram post link."
            return
        }
        inputFocused = false
        issue = nil
        let findings = SocialReader.read(source: source, caption: input.caption)
        let previous = center.tickets.first(where: { $0.matchesPost(source) })
        if let previous, previous.awaitingAssist || previous.action != .linkOnly || findings.isEmpty {
            review = previous
        } else {
            var ticket = SocialTicket(owner: owner.defaultsComponent, source: source, findings: findings)
            ticket.inheritBookmark(previous)
            ticket.findings.incomplete = findings.incomplete || input.observation.incomplete
            ticket.needsLookup = !findings.cafes.isEmpty
            review = ticket
        }
        text = ""
    }

    // A lazy row can move between sections without changing its ticket ID.
    // Capture progress here so the new section never reuses a stale action.
    private struct PostRow: Identifiable {
        let ticket: SocialTicket
        let checking: Bool
        var id: String { "\(ticket.id)-\(ticket.revision)-\(checking)" }
    }

    @ViewBuilder private func section(_ group: SocialTicket.Section) -> some View {
        let items = center.tickets.filter { $0.importSection == group }
        if !items.isEmpty {
            HStack {
                Text(group.rawValue).mugshotDisplay(size: 24).accessibilityAddTraits(.isHeader)
                Text(String(items.count)).font(.caption.bold()).foregroundStyle(Color.mugshotSageText)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.mugshotMint.opacity(0.32), in: Capsule())
            }.padding(.top, 6)
            let posts = items.map { PostRow(ticket: $0, checking: center.processing.contains($0.id)) }
            ForEach(posts) { post in row(post.ticket, busy: post.checking) }
        }
    }

    @ViewBuilder private func savedDestinations(_ ids: Set<UUID>) -> some View {
        ForEach(data.appData.cafes.filter { ids.contains($0.id) }) { cafe in
            Button { openCafe = cafe } label: {
                destinationLabel(cafe.name, symbol: "cup.and.saucer")
            }
        }
        if let openRecipe {
            ForEach(store.workspace.libraryItems.filter { ids.contains($0.id) }) { item in
                Button { openRecipe(item.id) } label: {
                    destinationLabel(item.displayName, symbol: item.isComponent ? "drop" : "book.closed")
                }.accessibilityIdentifier("social.openRecipe")
            }
        }
    }

    private func destinationLabel(_ title: String, symbol: String) -> some View {
        HStack {
            Label(title, systemImage: symbol).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
    }

    private func row(_ ticket: SocialTicket, busy: Bool) -> some View {
        let activity = busy ? center.activity[ticket.id] : nil
        let retry = !busy && center.canRetry(ticket)
        let paused = retry && !ticket.waitingForConnection
        let saved = Set(ticket.completed.values)
        let recipes = store.workspace.libraryItems.filter { saved.contains($0.id) }
        let names = recipes.map(\.displayName) +
            data.appData.cafes.filter { saved.contains($0.id) }.map(\.name)
        let title = paused && ticket.findings.isEmpty ? "Check paused" : ticket.title
        let label = !names.isEmpty ? ticket.deliveryTitle ?? title : title
        let checking = ticket.awaitingAssist ? "Checking the details…" :
            activity?.title(for: ticket.platform) ?? "Checking this post…"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if busy { SocialMugsy(moment: .reading(activity ?? .opening)).frame(width: 48, height: 48) }
                else if let first = recipes.first, !textSize.isAccessibilitySize {
                    RecipeArtwork(store: store, id: first.id, name: first.displayName, ratio: 1, radius: 12)
                        .frame(width: 48, height: 48).accessibilityHidden(true)
                } else if !textSize.isAccessibilitySize {
                    Image(systemName: ticket.isFinished ? "checkmark.circle" : (ticket.action == .linkOnly ? "link" : "tray"))
                        .font(.title3).foregroundStyle(Color.mugshotSageText).frame(width: 34)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    let byline = ticket.action == .linkOnly ? ticket.creator : nil
                    Text(busy ? checking : byline ?? label)
                        .font(.headline).lineLimit(textSize.isAccessibilitySize ? nil : 3)
                    if let activity, let fraction = activity.fraction {
                        ProgressView(value: fraction).tint(Color.mugshotSageText)
                            .accessibilityLabel(activity.title(for: ticket.platform))
                    }
                    adaptiveRow {
                        if byline != nil { Text(label) }
                        else if !label.hasPrefix(ticket.platform) { Text(ticket.platform) }
                        if byline == nil, let creator = ticket.creator { Text(creator).fontWeight(.semibold) }
                        Text(ticket.created.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                            .fixedSize(horizontal: false, vertical: true)
                    }.font(.caption).foregroundStyle(Color.roastBrown)
                }
                Spacer(minLength: 0)
                if !ticket.isFinished || ticket.needsSync.isEmpty {
                    Menu {
                        Button("Remove", systemImage: "trash", role: .destructive) { removing = ticket }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }.accessibilityLabel("Options for \(label)")
                }
            }
            if ticket.awaitingAssist {
                Label(ticket.assistState == .ready ? "Waiting to send selected details" : "Checking with OpenAI",
                      systemImage: "sparkles").font(.callout).foregroundStyle(Color.mugshotSageText)
            } else if paused {
                Text("Your link is saved. Try again to finish checking this post.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
            } else if !busy, ticket.waitingForConnection {
                Text("Your link is safe. We’ll try again the next time you open Mugshot.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
            } else if !busy, ticket.checkedPartOfLink {
                Text("We could only check part of the post. Your link is saved.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
            } else if !busy, ticket.action == .linkOnly, let status = ticket.previewStatus {
                Text(status == .unavailable ? "Couldn’t open the post. Your link is saved." :
                        "No clear cafe or recipe found. Your link is saved.")
                    .font(.callout).foregroundStyle(Color.roastBrown)
            }
            ForEach(ticket.cafeSources, id: \.placeID) { source in
                if !source.tip.isEmpty, let cafe = data.appData.cafes.first(where: { $0.appleMapsPlaceID == source.placeID }) {
                    Text(cafe.name + " · " + source.tip).font(.callout).foregroundStyle(Color.roastBrown)
                }
            }
            if !saved.isEmpty { savedDestinations(saved) }
            if let evidence = ticket.importEvidence {
                DisclosureGroup("How Mugshot found this") {
                    Text(evidence.summary)
                        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Color.roastBrown)
                    if ticket.assistState == .checked { Text("OpenAI checked the selected details.") }
                }.font(.footnote.weight(.medium)).padding(.vertical, 4)
            }
            if ticket.assistState == .limited || ticket.assistState == .unavailable {
                Text(ticket.assistState == .limited ? "Enhanced limit reached. Checked on this iPhone." :
                        "Enhanced check unavailable. Used this iPhone’s results.").font(.footnote)
            }
            if !ticket.needsSync.isEmpty { Text("Saved here · Waiting to sync").font(.caption) }
            if !ticket.isFinished, ticket.action != .linkOnly, !ticket.processingImport, !busy {
                if !ticket.completed.isEmpty && ticket.deliveryTitle == nil { Text("\(ticket.completed.count) already saved").font(.footnote) }
                Text("Review by \(ticket.expires.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(Color.roastBrown)
            }
            if !ticket.isFinished || !ticket.source.isEmpty {
                adaptiveRow(spacing: 16) {
                    if let original = SocialPostLink(ticket.source) {
                        Link(destination: original.url) {
                            Label("Original", systemImage: "arrow.up.right").frame(minHeight: 44)
                        }
                    }
                    if !textSize.isAccessibilitySize { Spacer() }
                    if retry {
                        Button("Try again") { center.retry(ticket) }
                            .frame(minHeight: 44).accessibilityIdentifier("social.retryPost")
                    } else if !ticket.isFinished, !ticket.processingImport, !busy {
                        Button(ticket.action == .linkOnly ? "Check post" : "Review") { review = ticket }
                            .frame(minHeight: 44).accessibilityIdentifier("social.reviewPost")
                    }
                }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            }
        }
        .padding(14).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.mugshotLine))
    }
}

private struct SocialAppReview: View {
    @State var ticket: SocialTicket
    let center: SocialImportCenter
    let close: () -> Void
    @State private var addingRecipe = false
    @State private var findingCafe = false

    var body: some View {
        if addingRecipe {
            RecipeImportReview(RecipeReader.read("", source: ticket.source),
                               components: HomeRecipeWorkspaceStore.shared.workspace.availableComponents,
                               onSave: { draft, confirmed in
                guard draft.source == ticket.source else { throw RecipeImportError.missingDetails }
                var revised = ticket
                revised.findings.recipes.append(draft)
                revised.reviewed.insert(draft.id)
                revised.confirm(confirmed ? .selection : .review)
                _ = try center.submit(revised)
            }, onClose: close)
        } else {
            SocialReviewView(ticket: ticket, inExtension: false, save: { try center.submit($0) }, close: close,
                             addRecipe: { current in
                ticket = current
                addingRecipe = true
            }, findCafe: { current in
                ticket = current
                var prompt = SocialCafe(name: "Choose a cafe")
                prompt.directoryChecked = true
                ticket.findings.cafes.append(prompt)
                findingCafe = true
            }).id(findingCafe)
        }
    }
}

/// Show only destinations committed during the current activation. Refresh,
/// background sync and a repeated share cannot replay a previous celebration.
struct SocialSaveNotice: View {
    @ObservedObject var center = SocialImportCenter.shared
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scene

    var body: some View {
        let entries = center.newlyFiled
        if !entries.isEmpty, scene == .active {
            HStack(alignment: .top, spacing: 10) {
                SocialMugsy(moment: .saved).frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Saved privately").font(.headline)
                    ForEach(entries.prefix(3)) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.subheadline.weight(.medium))
                            Text(item.kind == .cafe ? "Want to Try" : item.kind == .component ? "Recipes · Components" : "Recipes")
                                .font(.caption).foregroundStyle(Color.mugshotSageText)
                        }
                    }
                    if entries.count > 3 { Text("And \(entries.count - 3) more in Saved").font(.callout) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button { center.dismissNewSaves() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss saved items")
            }
            .foregroundStyle(Color.espressoBrown)
            .padding(12).background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.mugshotLine))
            .padding(.horizontal, 14).padding(.vertical, 6)
            .accessibilityIdentifier("social.filedNotice")
            .task(id: entries.map(\.id)) {
                guard !voiceOver else { return }
                do { try await Task.sleep(for: .seconds(7)) } catch { return }
                if center.newlyFiled == entries { center.dismissNewSaves() }
            }
        }
    }
}
#endif
