import SwiftUI

struct ModerationCasesView: View {
    let accountID: UUID
    @Environment(\.scenePhase) private var scenePhase
    @State private var kind = "report"
    @State private var status = "pending"
    @State private var items: [ModerationReviewCase] = []
    @State private var loading = false
    @State private var hasMore = false
    @State private var message: String?
    @State private var requestID = UUID()

    var body: some View {
        List {
            ModerationChoice(
                title: "Cases", selection: $kind,
                options: [("report", "Reports"), ("appeal", "Appeals")]
            )
            ModerationChoice(
                title: "Status", selection: $status,
                options: [("pending", "Pending"), ("reviewing", "Under review"), ("closed", "Closed")]
            )
            if loading { ProgressView("Loading cases…") }
            if let message {
                Text(message)
                Button("Try again") { Task { await load(more: false) } }
            }
            if !loading && message == nil && items.isEmpty { Text("No cases in this queue.") }
            ForEach(items) { item in
                NavigationLink {
                    ModerationCaseDetailView(accountID: accountID, original: item)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.headline)
                        Text(item.reason.replacingOccurrences(of: "_", with: " ").capitalized)
                        Text("Reference \(item.id.uuidString.prefix(8).lowercased())")
                            .font(.caption).foregroundStyle(Color.roastBrown)
                    }
                }
            }
            if hasMore {
                Button("Load more") { Task { await load(more: true) } }.disabled(loading)
            }
        }
        .navigationTitle("Reports and Appeals")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .tint(.mugshotSageText)
        .task(id: "\(kind)-\(status)-\(scenePhase)") {
            clear()
            if scenePhase == .active { await load(more: false) }
        }
        .refreshable { await load(more: false) }
    }

    private func clear() { requestID = UUID(); items = []; message = nil; hasMore = false; loading = false }

    @MainActor private func load(more: Bool) async {
        let request = UUID(); requestID = request
        loading = true; message = nil
        defer { if requestID == request { loading = false } }
        do {
            let page = try await ContentScreeningService(accountID: accountID)
                .cases(kind: kind, status: status, after: more ? items.last : nil)
            guard !Task.isCancelled, requestID == request, scenePhase == .active else { return }
            if more {
                let existing = Set(items.map(\.id))
                items += page.filter { !existing.contains($0.id) }
            } else { items = page }
            hasMore = page.count == 25
        } catch {
            guard requestID == request else { return }
            items = []; hasMore = false
            if !Task.isCancelled { message = "Cases are unavailable or your review access has changed." }
        }
    }
}

private struct ModerationCaseDetailView: View {
    let accountID: UUID
    let original: ModerationReviewCase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var keyboardClearance = DesignSystem.Space.md
    @State private var current: ModerationReviewCase?
    @State private var currentContent: ContentScreeningItem?
    @State private var resolution = ""
    @State private var newStatus = "resolved"
    @State private var action = ""
    @State private var endsAt = Date.now.addingTimeInterval(86400)
    @State private var busy = false
    @State private var confirming = false
    @State private var message: String?
    @State private var requestID = UUID()

    private var reasonLimit: Int { original.kind == "report" ? 80 : 1000 }
    private var validReason: Bool {
        (1...reasonLimit).contains(resolution.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }

    @ViewBuilder
    private func detail(_ label: String, value: String) -> some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline).foregroundStyle(Color.roastBrown)
                Text(value)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(label, value: value)
        }
    }

    private func outcomes(for item: ModerationReviewCase) -> [ModerationChoice.Option] {
        var options: [ModerationChoice.Option]
        if item.kind == "report" {
            options = [("resolved", "Resolve report"), ("dismissed", "Dismiss report")]
        } else {
            options = [("upheld", "Uphold enforcement"), ("reversed", "Reverse enforcement")]
            if item.revoked_at == nil { options.append(("modified", "Shorten enforcement")) }
        }
        if item.status == "pending" { options.append(("reviewing", "Start review")) }
        return options
    }

    private func actions(for item: ModerationReviewCase) -> [ModerationChoice.Option] {
        var options: [ModerationChoice.Option] = [("", "No enforcement action")]
        if ["visit", "comment", "cafe_list_comment"].contains(item.target_kind) {
            options.append(("content_hidden", "Hide reported content"))
        }
        return options + [
            ("warning", "Warn the content owner"),
            ("social_restricted", "Restrict owner's social access"),
            ("account_suspended", "Suspend owner's account")
        ]
    }

    private func reasonGuidance(for item: ModerationReviewCase) -> String {
        if newStatus == "reviewing" {
            return "Starting a review leaves the case open."
        }
        if item.kind == "appeal" {
            return "The member who appealed can read this reason."
        }
        if newStatus == "resolved" && !action.isEmpty {
            return "The affected member can read this reason. The reporter sees the status only."
        }
        return "The reporter sees the status only."
    }

    private var confirmationMessage: String {
        guard let current else { return "" }
        let outcome = outcomes(for: current).first { $0.code == newStatus }?.title ?? ""
        var lines = [outcome]
        if newStatus == "resolved", let chosen = actions(for: current).first(where: { $0.code == action }) {
            lines.append(chosen.title)
        }
        if newStatus == "modified" { lines.append("New end \(endsAt.formatted())") }
        lines.append(reasonGuidance(for: current))
        return lines.joined(separator: "\n")
    }

    var body: some View {
        Form {
            if let message { Text(message).foregroundStyle(Color.roastBrown) }
            if let current {
                Section("Case") {
                    detail("Status", value: current.status.capitalized)
                    detail("Reason", value: current.reason.replacingOccurrences(of: "_", with: " "))
                    if let statement = current.statement { Text(statement) }
                    if let text = current.subject_text, !text.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Saved report text").font(.subheadline.weight(.medium))
                            Text(text)
                        }
                    }
                    if let action = current.action_kind {
                        detail("Enforcement", value: action.replacingOccurrences(of: "_", with: " "))
                    }
                    if let ends = current.ends_at, let date = ModerationDateParser.date(from: ends) {
                        detail("Ends", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if current.revoked_at != nil { Text("This enforcement action has been revoked.") }
                    if let resolution = current.resolution {
                        detail("Resolution", value: resolution)
                    }
                    if current.kind == "report" {
                        if let currentContent {
                            NavigationLink("Inspect current shared content") {
                                ScreeningDetailView(accountID: accountID, item: currentContent, reviewing: true)
                            }
                        } else {
                            Text("Current shared content is unavailable. It may be Private, deleted, or outside screening. Saved report evidence remains separate.")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                    }
                }
                if current.self_review_conflict {
                    Text("Another appointed reviewer must handle this case because it involves your report, content, or appeal.")
                        .foregroundStyle(Color.roastBrown)
                } else if current.isOpen {
                    Section("Decision") {
                        ModerationChoice(title: "Outcome", selection: $newStatus, options: outcomes(for: current))
                        if current.kind == "report" && newStatus == "resolved" {
                            ModerationChoice(title: "Enforcement action", selection: $action, options: actions(for: current))
                            if ["social_restricted", "account_suspended"].contains(action) {
                                Text("This action has no scheduled end. It can be reversed through an appeal or by a moderation administrator.")
                                    .font(.footnote).foregroundStyle(Color.roastBrown)
                            }
                        }
                        if current.kind == "appeal" && newStatus == "modified" {
                            if textSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("New end").font(.subheadline)
                                    DatePicker("New end", selection: $endsAt, in: Date.now...)
                                        .labelsHidden()
                                }
                            } else {
                                DatePicker("New end", selection: $endsAt, in: Date.now...)
                            }
                            Text("The new end must be earlier than the existing end, if one is set.")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        ModerationReasonField(
                            title: "Resolution reason",
                            guidance: "\(reasonGuidance(for: current)) Use 1 to \(reasonLimit.formatted()) characters.",
                            text: $resolution, limit: reasonLimit
                        )
                        Button("Review and record decision") { confirming = true }
                            .disabled(!validReason)
                    }.disabled(busy)
                }
                if !current.history.isEmpty {
                    Section("Recent review history") {
                        ForEach(Array(current.history.enumerated()), id: \.offset) { _, event in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.event_kind.replacingOccurrences(of: "_", with: " ").capitalized)
                                if let note = event.internal_note {
                                    Text("Internal note").font(.footnote.weight(.semibold))
                                    Text(note).font(.footnote)
                                }
                            }
                        }
                    }
                }
            }
            Button(busy ? "Loading…" : "Refresh case") { Task { await load() } }.disabled(busy)
        }
        .navigationTitle(original.title)
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .tint(.mugshotSageText)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.bottom, keyboardClearance)
        .mugshotKeyboardControls()
        .confirmationDialog("Record this decision?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Record decision", role: .destructive) { Task { await submit() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmationMessage)
        }
        .task(id: scenePhase) {
            clear()
            newStatus = original.kind == "report" ? "resolved" : "upheld"
            if scenePhase == .active { await load() }
        }
    }

    private func clear() {
        requestID = UUID(); current = nil; currentContent = nil; resolution = ""; action = ""
        confirming = false; message = nil; busy = false
    }

    @MainActor private func load() async {
        let request = UUID(); requestID = request
        busy = true; current = nil; currentContent = nil; message = nil
        defer { if requestID == request { busy = false } }
        do {
            let service = try ContentScreeningService(accountID: accountID)
            let item = try await service.reviewCase(original)
            let content = item?.kind == "report" ? try await service.reportContent(original.id) : nil
            guard !Task.isCancelled, requestID == request, scenePhase == .active else { return }
            current = item
            currentContent = content
            newStatus = original.kind == "report" ? "resolved" : "upheld"
            action = ""; confirming = false
            if item == nil { message = "This case is no longer available." }
        } catch {
            if requestID == request && !Task.isCancelled { message = "Couldn’t load this case. Refresh to try again." }
        }
    }

    @MainActor private func submit() async {
        guard !busy, validReason, let current else { return }
        let request = UUID(); requestID = request; busy = true
        defer { if requestID == request { busy = false } }
        do {
            let applied = try await ContentScreeningService(accountID: accountID).resolveCase(
                current, status: newStatus, resolution: resolution.trimmingCharacters(in: .whitespacesAndNewlines),
                action: newStatus == "resolved" ? action : "", endsAt: newStatus == "modified" ? endsAt : nil
            )
            guard !Task.isCancelled, requestID == request, scenePhase == .active else { return }
            self.current = nil; resolution = ""
            message = applied ? "Decision recorded. Refresh to see the updated case." : "The case changed. Refresh before deciding."
        } catch {
            guard requestID == request else { return }
            self.current = nil
            message = "The decision could not be confirmed. Refresh before retrying. A shortened action must have a future end earlier than its current end."
        }
    }
}

/// The standard form picker truncates long actions on smaller phones.
/// Show the same options and values with room for the selected action.
struct ModerationChoice: View {
    typealias Option = (code: String, title: String)
    let title: String
    @Binding var selection: String
    let options: [Option]

    private var selectedTitle: String {
        options.first { $0.code == selection }?.title ?? selection.replacingOccurrences(of: "_", with: " ")
    }

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.code) { option in
                    Text(option.title).tag(option.code)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.medium))
                        .accessibilityHidden(true)
                }
                Text(selectedTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.mugshotSageText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(selectedTitle)
    }
}

struct ModerationReasonField: View {
    let title: String
    let guidance: String
    @Binding var text: String
    let limit: Int

    var body: some View {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(guidance)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text)
                .mugshotInput()
                .frame(minHeight: 110)
                .padding(6)
                .overlay {
                    RoundedRectangle(cornerRadius: DesignSystem.Radius.control)
                        .stroke(Color.mugshotSage, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel(title)
            Text(count > limit
                 ? "\(count - limit) \(count - limit == 1 ? "character" : "characters") over the limit."
                 : "\(count) of \(limit.formatted()) characters")
                .font(.footnote.weight(count > limit ? .semibold : .regular))
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }
}
