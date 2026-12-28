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
        let review = center.tickets.filter { !$0.isFinished && $0.action != .linkOnly }.count
        let links = center.tickets.filter { $0.action == .linkOnly }.count
        if center.owner == owner, review > 0 || (includeLinks && links > 0) || center.issue != nil {
            Button(action: open) {
                HStack(spacing: 10) {
                    if center.processing.isEmpty {
                        Image(systemName: review > 0 ? "tray" : "link").frame(width: 26)
                    } else { ProgressView().frame(width: 26) }
                    VStack(alignment: .leading, spacing: 3) {
                        if !center.processing.isEmpty { Text("Checking shared posts…") }
                        else if review > 0 { Text("To review · \(review)") }
                        else if center.issue != nil { Text("Check shared posts") }
                        else { Text("Saved links · \(links)") }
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

struct SocialImportsView: View {
    let owner: LocalAccountScope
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
                        section("To review", items: center.tickets.filter { !$0.isFinished && $0.action != .linkOnly })
                        source
                        section("Saved links", items: center.tickets.filter { $0.action == .linkOnly })
                        section("Saved from posts", items: center.tickets.filter(\.isFinished))
                    }
                    .frame(maxWidth: 640).padding(18)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationTitle("Shared posts").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("social.inboxClose")
                }
            }
        }
        .foregroundStyle(Color.espressoBrown).tint(Color.mugshotSageText).preferredColorScheme(.light)
        .onChange(of: center.owner) { _, active in if active != owner { review = nil; dismiss() } }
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
        } message: { _ in
            Text("Everything already saved to Recipes and Want to Try stays there.")
        }
    }

    private func adaptiveRow<Content: View>(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: spacing))
        return layout { content() }
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if center.tickets.isEmpty {
                    Image("MugsyPoseGuide").resizable().scaledToFit().frame(width: 74, height: 74)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Import a post").mugshotDisplay(size: 24)
                    Text("In TikTok or Instagram, tap Share and choose Mugshot. You can also paste a post here.")
                        .font(.callout).foregroundStyle(Color.roastBrown)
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
                Label("Only you can see these imports.", systemImage: "lock").font(.footnote)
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
        if let previous, previous.action != .linkOnly || findings.isEmpty {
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

    @ViewBuilder private func section(_ name: String, items: [SocialTicket]) -> some View {
        if !items.isEmpty {
            Text(name).font(.headline).accessibilityAddTraits(.isHeader)
            let posts = items.map { PostRow(ticket: $0, checking: center.processing.contains($0.id)) }
            ForEach(posts) { post in row(post.ticket, busy: post.checking) }
        }
    }

    private func row(_ ticket: SocialTicket, busy: Bool) -> some View {
        let activity = busy ? center.activity[ticket.id] : nil
        let retry = !busy && center.canRetry(ticket)
        let paused = retry && !ticket.waitingForConnection
        let saved = Set(ticket.completed.values)
        let names = store.workspace.libraryItems.filter { saved.contains($0.id) }.map(\.displayName) +
            data.appData.cafes.filter { saved.contains($0.id) }.map(\.name)
        let title = paused && ticket.findings.isEmpty ? "Check paused" : ticket.title
        let label = ticket.isFinished && !names.isEmpty ? names.joined(separator: " · ") : title
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if busy { SocialMugsy(moment: .reading(activity ?? .opening)).frame(width: 48, height: 48) }
                else if !textSize.isAccessibilitySize {
                    Image(systemName: ticket.isFinished ? "checkmark.circle" : (ticket.action == .linkOnly ? "link" : "tray"))
                        .font(.title3).foregroundStyle(Color.mugshotSageText).frame(width: 34)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    let byline = ticket.action == .linkOnly ? ticket.creator : nil
                    Text(busy ? activity?.title(for: ticket.platform) ?? "Checking this post…" : byline ?? label)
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
            if paused {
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
            if !ticket.needsSync.isEmpty { Text("Saved here · Waiting to sync").font(.caption) }
            if !ticket.isFinished, ticket.action != .linkOnly, !busy {
                if !ticket.completed.isEmpty { Text("\(ticket.completed.count) already saved").font(.footnote) }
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
                    } else if !ticket.isFinished, !busy {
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
#endif
