import SwiftUI

struct EnforcementStatusBanner: View {
    let action: ModerationEnforcementAction
    let additionalActiveCount: Int
    let review: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                Button(action: review) {
                    HStack(spacing: DesignSystem.Space.sm) {
                        Text(action.actionKind.title)
                            .font(.footnote.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Review")
                .accessibilityInputLabels([Text(action.actionKind.title), Text("Review")])
                .accessibilityValue("\(action.actionKind.title). \(bannerMessage)")
                .accessibilityHint("Opens safety status and appeal options")
            } else {
                HStack(spacing: 12) {
                    Image(systemName: action.actionKind.systemImage)
                        .font(.body.weight(.semibold))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(action.actionKind.title)
                            .font(.subheadline.weight(.semibold))
                        Text(bannerMessage)
                            .font(.footnote)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)

                    Button(action: review) {
                        Text("Review")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 52, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("Opens safety status and appeal options")
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 680, alignment: .leading)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.espressoBrown)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.sandBeige)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("enforcementStatusBanner")
    }

    private var bannerMessage: String {
        let suffix = additionalActiveCount > 0
            ? " There \(additionalActiveCount == 1 ? "is" : "are") \(additionalActiveCount) more active \(additionalActiveCount == 1 ? "decision" : "decisions")."
            : ""
        return switch action.actionKind {
        case .warning:
            "Review this safety notice. No feature is limited by the warning itself.\(suffix)"
        case .contentHidden:
            "One of your shared items is hidden. Your private journal is unchanged.\(suffix)"
        case .socialRestricted, .accountSuspended:
            "Your private journal, export, account controls, and appeal access remain available.\(suffix)"
        }
    }
}

struct EnforcementCenterView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var actions: [ModerationEnforcementAction] = []
    @State private var reportReceipts: [SafeReportReceipt] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var enforcementLoadError: String?
    @State private var reportsLoadError: String?
    @State private var statusMessage: String?
    @State private var appealRequest: ModerationEnforcementAction?
    @State private var appealText = ""
    @State private var submittingActionID: UUID?
    @State private var loadedAccountID: UUID?
    @State private var appealMutationID: UUID?

    var body: some View {
        Form {
            Section {
                Label {
                    Text("Safety decisions never remove your private journal. You can still export your data, manage your account, and appeal an enforcement decision.")
                } icon: {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.mugshotSageText)
                }
                .accessibilityElement(children: .combine)
            } header: {
                Text("Your account")
            }

            if let statusMessage {
                Section {
                    Label(statusMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityElement(children: .combine)
                }
            }

            if let errorMessage, !actions.isEmpty || !reportReceipts.isEmpty {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityElement(children: .combine)
                }
            }

            enforcementSection
            reportsSection
        }
        .tint(.mugshotSageText)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Safety and Account Status")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: authModel.authenticatedUser?.id) { _, accountID in
            resetAccountBoundState(for: accountID)
        }
        .task(id: authModel.authenticatedUser?.id) { await load() }
        .refreshable { await load() }
        .sheet(item: $appealRequest) { action in
            ModerationAppealSheet(
                action: action,
                statement: $appealText,
                isSubmitting: submittingActionID == action.id,
                onCancel: { appealRequest = nil },
                onSubmit: { Task { await submitAppeal(for: action) } }
            )
        }
    }

    @ViewBuilder
    private var enforcementSection: some View {
        Section {
            if authModel.authenticatedUser == nil {
                ContentUnavailableView(
                    "Sign in required",
                    systemImage: "person.badge.key.fill",
                    description: Text("Sign in to view your account status and appeals.")
                )
            } else if isLoading && actions.isEmpty {
                loadingRow("Checking account status…")
            } else if let enforcementLoadError, actions.isEmpty {
                retryState(
                    title: "Couldn’t check account status",
                    message: enforcementLoadError
                )
            } else if actions.isEmpty {
                ContentUnavailableView(
                    "No enforcement decisions",
                    systemImage: "checkmark.shield.fill",
                    description: Text("There are no current or recent safety decisions on your account or content.")
                )
            } else {
                if let enforcementLoadError {
                    staleRefreshState(
                        title: "Couldn’t refresh account status",
                        message: enforcementLoadError
                    )
                }
                ForEach(actions) { action in
                    enforcementRow(action)
                }
            }
        } header: {
            Text("Enforcement decisions")
        } footer: {
            Text("Mugshot reviews appeals. Status and any decision for you appear here. Reporter identity, evidence and internal review notes stay private. During alpha, response times can vary.")
                .foregroundStyle(Color.roastBrown)
        }
    }

    @ViewBuilder
    private var reportsSection: some View {
        Section {
            if authModel.authenticatedUser == nil {
                EmptyView()
            } else if isLoading && reportReceipts.isEmpty {
                loadingRow("Loading your reports…")
            } else if let reportsLoadError, reportReceipts.isEmpty {
                retryState(
                    title: "Couldn’t load report history",
                    message: reportsLoadError
                )
            } else if reportReceipts.isEmpty {
                Text("Reports you submit will appear here with their review status.")
                    .font(.footnote)
                    .foregroundStyle(Color.secondaryText)
                    .padding(.vertical, 4)
            } else {
                if let reportsLoadError {
                    staleRefreshState(
                        title: "Couldn’t refresh report history",
                        message: reportsLoadError
                    )
                }
                ForEach(reportReceipts) { receipt in
                    VStack(alignment: .leading, spacing: 5) {
                        let header = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                        header {
                            Text(reportTargetTitle(receipt.targetKind))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.espressoBrown)
                            if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                            Text(reportStatusTitle(receipt.status))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.mugshotSageText)
                        }
                        Text(receipt.reason.title)
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                        if let date = ModerationDateParser.date(from: receipt.createdAt) {
                            Text(date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(Color.roastBrown)
                        }
                        if let resolution = receipt.resolutionCode,
                           !resolution.isEmpty {
                            Text("Resolution: \(friendlyCode(resolution))")
                                .font(.footnote)
                                .foregroundStyle(Color.secondaryText)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Reports you submitted")
        } footer: {
            Text("Mugshot shows the status of your report without revealing private moderation details or action taken on another person’s account.")
        }
    }

    private func enforcementRow(_ action: ModerationEnforcementAction) -> some View {
        let pending = pendingAppeal(for: action)
        return VStack(alignment: .leading, spacing: 10) {
            let header = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            header {
                Image(systemName: action.actionKind.systemImage)
                    .foregroundStyle(action.isActive ? Color.espressoBrown : Color.roastBrown)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(action.actionKind.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                    Text(action.isActive ? "Active" : "No longer active")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(action.isActive ? Color.espressoBrown : Color.roastBrown)
                }
                if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(action.subjectTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondaryText)
            }

            Text("Reason: \(action.reasonTitle)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
            Text(action.actionKind.impact)
                .font(.footnote)
                .foregroundStyle(Color.secondaryText)

            if let endsAt = ModerationDateParser.date(from: action.endsAt) {
                Text("Scheduled to end \(endsAt.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.caption)
                    .foregroundStyle(Color.roastBrown)
            }

            if let status = action.appealStatus {
                Divider()
                Label("Appeal: \(status.title)", systemImage: "arrow.uturn.backward.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                if let summary = action.appealResolutionSummary,
                   !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                }
            } else if let pending {
                Divider()
                Label(
                    "Appeal delivery is unconfirmed",
                    systemImage: "wifi.exclamationmark"
                )
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                Text("Retry sends the exact saved appeal with the same receipt, so it cannot create a duplicate.")
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText)
                Button(submittingActionID == action.id ? "Retrying…" : "Retry Appeal") {
                    Task { await retryAppeal(pending, for: action) }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(submittingActionID != nil)
            } else if action.canAppeal {
                Divider()
                Button("Appeal Decision") {
                    appealText = ""
                    appealRequest = action
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func loadingRow(_ message: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(message)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }

    private func retryState(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "wifi.exclamationmark")
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.secondaryText)
            Button("Try again") { Task { await load() } }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.vertical, 8)
    }

    private func staleRefreshState(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "wifi.exclamationmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
            Text("Showing the last information loaded for this account. \(message)")
                .font(.caption)
                .foregroundStyle(Color.secondaryText)
            Button("Try again") { Task { await load() } }
                .buttonStyle(SecondaryButtonStyle())
                .font(.footnote.weight(.semibold))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func resetAccountBoundState(for accountID: UUID?) {
        actions = []
        reportReceipts = []
        isLoading = false
        errorMessage = nil
        enforcementLoadError = nil
        reportsLoadError = nil
        statusMessage = nil
        appealRequest = nil
        appealText = ""
        submittingActionID = nil
        appealMutationID = nil
        loadedAccountID = nil
    }

    @MainActor
    private func load() async {
        guard let expectedAccountID = authModel.authenticatedUser?.id else {
            actions = []
            reportReceipts = []
            errorMessage = nil
            enforcementLoadError = nil
            reportsLoadError = nil
            loadedAccountID = nil
            isLoading = false
            return
        }
        if loadedAccountID != expectedAccountID {
            actions = []
            reportReceipts = []
            errorMessage = nil
            enforcementLoadError = nil
            reportsLoadError = nil
        }
        errorMessage = nil
        isLoading = true
        defer {
            if authModel.authenticatedUser?.id == expectedAccountID {
                isLoading = false
            }
        }
        let service: SocialSafetyService
        do {
            service = SocialSafetyService(
                client: try SupabaseClientProvider.shared.client()
            )
        } catch {
            let message = MugshotUserFacingError.message(for: error, context: .loading)
            enforcementLoadError = message
            reportsLoadError = message
            return
        }

        do {
            let loadedActions = try await service.enforcementState(
                accountID: expectedAccountID
            )
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == expectedAccountID else { return }
            actions = loadedActions
            enforcementLoadError = nil
            loadedAccountID = expectedAccountID
        } catch is CancellationError {
            return
        } catch {
            guard authModel.authenticatedUser?.id == expectedAccountID else { return }
            enforcementLoadError = MugshotUserFacingError.message(for: error, context: .loading)
        }

        do {
            let loadedReports = try await service.reportReceipts(
                accountID: expectedAccountID
            )
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == expectedAccountID else { return }
            reportReceipts = loadedReports
            reportsLoadError = nil
            loadedAccountID = expectedAccountID
        } catch is CancellationError {
            return
        } catch {
            guard authModel.authenticatedUser?.id == expectedAccountID else { return }
            reportsLoadError = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func submitAppeal(for action: ModerationEnforcementAction) async {
        await deliverAppeal(for: action, statement: appealText)
    }

    @MainActor
    private func retryAppeal(
        _ pending: PendingModerationAppeal,
        for action: ModerationEnforcementAction
    ) async {
        await deliverAppeal(for: action, statement: pending.statement)
    }

    @MainActor
    private func deliverAppeal(
        for action: ModerationEnforcementAction,
        statement: String
    ) async {
        guard let accountID = authModel.authenticatedUser?.id,
              submittingActionID == nil,
              actions.contains(where: { $0.id == action.id }) else { return }
        let normalized = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count >= 10 else { return }

        let mutationID = UUID()
        appealMutationID = mutationID
        submittingActionID = action.id
        errorMessage = nil
        let outcome: ModerationAppealSubmissionOutcome
        do {
            outcome = try await SocialSafetyService(
                client: try SupabaseClientProvider.shared.client()
            ).submitAppeal(
                accountID: accountID,
                actionID: action.id,
                statement: normalized
            )
        } catch {
            guard appealMutationID == mutationID,
                  authModel.authenticatedUser?.id == accountID,
                  actions.contains(where: { $0.id == action.id }) else { return }
            appealMutationID = nil
            submittingActionID = nil
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
            return
        }

        guard appealMutationID == mutationID,
              authModel.authenticatedUser?.id == accountID,
              actions.contains(where: { $0.id == action.id }) else { return }
        appealMutationID = nil
        submittingActionID = nil
        appealRequest = nil
        switch outcome {
        case .submitted:
            statusMessage = "Appeal submitted. You can follow its status here."
            await load()
        case .deliveryUnconfirmed:
            errorMessage = "Appeal delivery couldn’t be confirmed. It is saved on this device for a safe retry."
        }
    }

    private func pendingAppeal(
        for action: ModerationEnforcementAction
    ) -> PendingModerationAppeal? {
        guard let accountID = authModel.authenticatedUser?.id else { return nil }
        return ModerationAppealReceiptStore.shared.pending(
            accountID: accountID,
            actionID: action.id
        )
    }

    private func reportTargetTitle(_ targetKind: String) -> String {
        switch targetKind {
        case "visit": "MugShot report"
        case "comment", "cafe_list_comment": "Comment report"
        default: "Account report"
        }
    }

    private func reportStatusTitle(_ status: String) -> String {
        switch status {
        case "pending": "Submitted"
        case "reviewing": "Under review"
        case "resolved": "Resolved"
        case "dismissed": "Closed"
        default: friendlyCode(status)
        }
    }

    private func friendlyCode(_ code: String) -> String {
        code
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }
}

private struct ModerationAppealSheet: View {
    let action: ModerationEnforcementAction
    @Binding var statement: String
    let isSubmitting: Bool
    let onCancel: () -> Void
    let onSubmit: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Decision") {
                    MugshotFormValue(label: "Action", value: action.actionKind.title)
                    MugshotFormValue(label: "Reason", value: action.reasonTitle)
                    MugshotFormValue(label: "Applies to", value: action.subjectTitle)
                }

                Section {
                    TextEditor(text: $statement)
                        .mugshotInput()
                        .frame(minHeight: 150)
                        .accessibilityLabel("Appeal statement")
                    Text("\(statement.count) of 2,000 characters")
                        .font(.caption)
                        .foregroundStyle(
                            statement.count > 2000 ? Color.espressoBrown : Color.roastBrown
                        )
                } header: {
                    Text("What should the reviewer know?")
                } footer: {
                    Text("Use 10 to 2,000 characters. Include context that may change the decision. Leave out passwords, payment details and other sensitive information.")
                }

                Section {
                    Text("Submitting does not pause an active decision. You can return to Safety and Account Status to see the outcome.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaPadding(.bottom, DesignSystem.Space.md)
            .mugshotKeyboardControls()
            .navigationTitle("Appeal Decision")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.creamWhite, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .disabled(isSubmitting)
                }
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button(isSubmitting ? "Submitting…" : "Submit", action: onSubmit)
                        .disabled(
                            isSubmitting
                                || statement.trimmingCharacters(in: .whitespacesAndNewlines).count < 10
                                || statement.count > 2000
                        )
                }
            }
            .interactiveDismissDisabled(isSubmitting)
        }
    }
}

#if DEBUG
/// Exercises presentation and cancellation with synthetic data and no account.
struct SafetyPresentationPreview: View {
    @State private var sheet: Selection?
    @State private var statement = ""
    private enum Selection: String, Identifiable {
        case report, comment, appeal
        var id: String { rawValue }
    }
    static let previewAction = ModerationEnforcementAction(
        actionID: UUID(), actionKind: .contentHidden, subjectKind: "comment", subjectID: UUID(),
        reasonCode: "spam", startsAt: "2026-01-01T00:00:00Z", endsAt: nil, revokedAt: nil,
        isActive: true, appealEligible: true, appealID: nil, appealStatus: nil,
        appealSubmittedAt: nil, appealReviewedAt: nil, appealResolutionSummary: nil
    )

    var body: some View {
        ScrollView {
            EnforcementStatusBanner(action: Self.previewAction, additionalActiveCount: 1) {
                sheet = .appeal
            }
            Button("Report a comment") { sheet = .report }
                .buttonStyle(SecondaryButtonStyle())
            Button("Edit my comment") { sheet = .comment }
                .buttonStyle(SecondaryButtonStyle())
            MugshotConnectionNotice(kind: .reminder, message: "The reminder couldn’t open. Check your connection.") {}
        }
        .background(Color.creamWhite)
        .sheet(item: $sheet) { selection in
            Group {
                switch selection {
                case .report:
                    SafetyReportDetailsSheet(targetLabel: "comment", onSubmit: { _ in })
                case .comment:
                    EditCommentSheet(initialText: "An oat latte", isSaving: false,
                                     errorMessage: "Your edit couldn’t be saved.", onSave: { _ in })
                case .appeal:
                    ModerationAppealSheet(action: Self.previewAction, statement: $statement, isSubmitting: false,
                                          onCancel: { sheet = nil }, onSubmit: {})
                }
            }
            .modifier(MugshotDebugDynamicTypeModifier())
        }
    }
}
#endif
