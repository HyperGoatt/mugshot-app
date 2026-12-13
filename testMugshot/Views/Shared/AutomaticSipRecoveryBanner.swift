import SwiftUI

struct AutomaticSipRecoveryBanner: View {
    let state: AutomaticSipRecoveryState
    let issues: [AutomaticSipRecoveryIssue]
    let retry: () -> Void
    let review: () -> Void
    @State private var isDismissed = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if state != .idle, !isDismissed {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        if !textSize.isAccessibilitySize {
                            statusIcon
                                .accessibilityHidden(true)
                                .padding(.top, 12)
                        }
                        if textSize.isAccessibilitySize {
                            // Review has the complete reason for each interrupted save.
                            Text(compactStatus)
                                .font(.footnote.bold())
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .accessibilityLabel(title)
                                .accessibilityValue(message)
                        } else {
                            ViewThatFits(in: .vertical) {
                                explanation.fixedSize(horizontal: false, vertical: true)
                                ScrollView { explanation }
                            }
                            .frame(maxWidth: .infinity, maxHeight: 144, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        if state.canDismiss {
                            Button {
                                isDismissed = true
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 17, weight: .semibold))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Hide recovery message")
                            .accessibilityHint("Hides this message. Your sip and its recovery copy stay in place.")
                            .accessibilityIdentifier("automaticSipRecoveryBanner.dismiss")
                        }
                    }
                    if state.canRetry {
                        HStack(spacing: 20) {
                            Button(action: retry) {
                                Text(state.allConfirmed(in: issues) ? "Finish" : "Retry").bold().frame(minWidth: 52, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityHint(retryHint)
                            if state.canReview {
                                Button(action: review) {
                                    Text("Review").frame(minWidth: 52, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityHint("Shows which sip needs attention and why")
                            }
                        }
                        .font(.subheadline)
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.roastBrown)
                        .padding(.leading, textSize.isAccessibilitySize ? 0 : 18)
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, DesignSystem.Space.md)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .foregroundStyle(Color.espressoBrown)
                .background(Color.sandBeige)
                .overlay(alignment: .bottom) {
                    Divider().overlay(Color.mugshotLine)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("automaticSipRecoveryBanner")
            }
        }
        .onChange(of: state) { _, nextState in
            switch nextState {
            case .idle, .recovering:
                isDismissed = false
            case .pending, .waitingForNetwork, .failed, .localDataUnavailable:
                break
            }
        }
    }

    // A lengthy recovery explanation must not push the underlying tab offscreen.
    private var explanation: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .recovering:
            ProgressView()
                .controlSize(.small)
                .tint(.espressoBrown)
        case .waitingForNetwork:
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
        case .failed:
            Image(systemName: state.allConfirmed(in: issues)
                  ? "checkmark.circle.fill" : "exclamationmark.arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
        case .localDataUnavailable:
            Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
        case .pending:
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.espressoBrown)
        case .idle:
            EmptyView()
        }
    }

    private var title: String {
        switch state {
        case .idle: ""
        case .pending: "Waiting to save"
        case .waitingForNetwork: "Waiting for a connection"
        case .recovering: "Finishing your save"
        case .failed(let count, _, _) where count > 1:
            "\(count) saves need attention"
        case .failed(_, let published, _):
            published ? "Save confirmed" : "Save needs attention"
        case .localDataUnavailable: "Can’t check saved drafts"
        }
    }

    private var compactStatus: String {
        let count = state.pendingCount
        let sips = count == 1 ? "1 sip" : "\(count) sips"
        switch state {
        case .idle: return ""
        case .pending: return "\(sips) waiting to save"
        case .waitingForNetwork: return "\(sips) waiting for a connection"
        case .recovering: return "Finishing \(sips)"
        case .failed, .localDataUnavailable: return title
        }
    }

    private var message: String {
        switch state {
        case .idle:
            ""
        case .pending(let count):
            countMessage(count, suffix: "will retry while Mugshot is active.")
        case .waitingForNetwork(let count):
            countMessage(count, suffix: "will retry when you’re online.")
        case .recovering(let count):
            countMessage(count, suffix: "is being checked against your saved details.")
        case .failed(let count, let published, _) where count > 1:
            if state.allConfirmed(in: issues) {
                "All of these sips are saved. Some steps still need to finish."
            } else if published {
                "At least one sip is saved. Review the results before trying again."
            } else {
                "Review the results to see which saves need your help."
            }
        case .failed(_, _, let message):
            message
        case .localDataUnavailable(let message):
            message
        }
    }

    private func countMessage(_ count: Int, suffix: String) -> String {
        let noun = count == 1 ? "sip" : "sips"
        let verb = count == 1 ? suffix : suffix.replacingOccurrences(of: "is ", with: "are ")
        return "\(count) \(noun) \(verb)"
    }

    private var retryHint: String {
        if case .localDataUnavailable = state {
            return "Checks the protected local queue again without changing stored data"
        }
        return state.pendingCount > 1
            ? "Checks each eligible sip and continues its original save"
            : "Checks the same sip before continuing the save"
    }
}

private extension AutomaticSipRecoveryState {
    var canRetry: Bool {
        switch self {
        case .failed, .localDataUnavailable:
            return true
        case .idle, .pending, .waitingForNetwork, .recovering:
            return false
        }
    }

    var canDismiss: Bool {
        switch self {
        case .failed, .localDataUnavailable:
            return true
        case .idle, .pending, .waitingForNetwork, .recovering:
            return false
        }
    }

    var canReview: Bool {
        switch self {
        case .failed, .localDataUnavailable: true
        case .idle, .pending, .waitingForNetwork, .recovering: false
        }
    }

    func allConfirmed(in issues: [AutomaticSipRecoveryIssue]) -> Bool {
        // The summary flag means at least one confirmed publication. A
        // network or account interruption can also leave a partial report.
        guard case .failed(let count, true, _) = self, count > 0 else { return false }
        return issues.count == count && issues.allSatisfy(\.isPublished)
    }
}

struct AutomaticSipRecoveryReviewView: View {
    let state: AutomaticSipRecoveryState
    let issues: [AutomaticSipRecoveryIssue]
    let onRetry: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Mugshot checks the original sip, account and photos. A confirmed sip can be Private. Recovery won’t post it again.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                    if case .failed(let count, _, _) = state, count > issues.count {
                        let remaining = count - issues.count
                        Text(remaining == 1 ? "1 sip still needs a check." : "\(remaining) sips still need a check.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                    }
                }

                if issues.isEmpty {
                    Section("Protected queue") {
                        Label(
                            "Mugshot couldn’t read the local recovery summary. The stored queue was left unchanged.",
                            systemImage: "externaldrive.badge.exclamationmark"
                        )
                    }
                } else {
                    Section("Sips needing attention") {
                        ForEach(issues) { issue in
                            VStack(alignment: .leading, spacing: 7) {
                                Label(
                                    issue.isPublished && issue.category == .localStorage
                                        ? "Finishing on this device" : issue.category.title,
                                    systemImage: icon(for: issue.category)
                                )
                                    .font(.headline)
                                    .foregroundStyle(Color.espressoBrown)
                                Text(issue.message)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondaryText)
                                Text(issue.visitID.uuidString.lowercased())
                                    .font(.caption.monospaced())
                                    .foregroundStyle(Color.roastBrown)
                                    .textSelection(.enabled)
                                Text(issue.isPublished ? "Server save confirmed" : "Save not yet confirmed")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.mugshotSageText)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section {
                    Button(
                        state.allConfirmed(in: issues) ? "Finish eligible saves" : "Retry eligible saves",
                        action: onRetry
                    )
                        .fontWeight(.semibold)
                } footer: {
                    Text("If photos are missing or details need fixing, the sip stays here for review.")
                }
            }
            .tint(.mugshotSageText)
            .navigationTitle("Save recovery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func icon(for category: SipRecoveryFailureCategory) -> String {
        switch category {
        case .authentication: "person.crop.circle.badge.exclamationmark"
        case .network: "wifi.exclamationmark"
        case .missingMedia: "photo.badge.exclamationmark"
        case .invalidPayload: "doc.badge.ellipsis"
        case .publicationSetup: "arrow.trianglehead.2.clockwise.rotate.90"
        case .localStorage: "externaldrive.badge.exclamationmark"
        }
    }
}

#if DEBUG
struct AutomaticSipRecoveryBannerPreviewHost: View {
    @State private var showsReview = false
    @Environment(\.dynamicTypeSize) private var textSize

    private var previewState: AutomaticSipRecoveryState {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--recovery-preview=waiting") { return .waitingForNetwork(2) }
        if args.contains("--recovery-preview=processing") { return .recovering(1) }
        if args.contains("--recovery-preview=queued") { return .pending(1) }
        if args.contains("--recovery-preview=unavailable") {
            return .localDataUnavailable(message: "Mugshot couldn’t read your saved drafts. Your local copy is unchanged.")
        }
        if args.contains("--recovery-preview=mixed") {
            return .failed(count: 2, published: true, message: "A saved photo is missing. Review this sip to continue.")
        }
        if args.contains("--recovery-preview=partial") {
            return .failed(count: 2, published: true, message: "This sip is already saved. Finish when you reconnect.")
        }
        if args.contains("--recovery-preview=failed") {
            return .failed(count: 1, published: false, message: "A saved photo is missing. Review this sip to continue.")
        }
        return .failed(
            count: 1, published: true,
            message: "This sip is already saved. Mugshot couldn’t clear the recovery copy on this device."
        )
    }

    private var previewIssues: [AutomaticSipRecoveryIssue] {
        guard case .failed(_, let published, let message) = previewState else { return [] }
        let mixed = ProcessInfo.processInfo.arguments.contains("--recovery-preview=mixed")
        var issues = [AutomaticSipRecoveryIssue(
            visitID: UUID(uuidString: "6b50780a-0fd1-4182-93ea-8a33befea2ff")!,
            category: mixed || !published ? .missingMedia : .localStorage,
            isPublished: !mixed && published,
            message: message
        )]
        if mixed {
            issues.append(AutomaticSipRecoveryIssue(
                visitID: UUID(uuidString: "e19f97ac-5148-485c-8e03-5dc845f19164")!,
                category: .localStorage,
                isPublished: true,
                message: "This sip is already saved. Mugshot couldn’t clear the recovery copy on this device."
            ))
        }
        return issues
    }

    var body: some View {
        VStack(spacing: 0) {
            AutomaticSipRecoveryBanner(
                state: previewState,
                issues: previewIssues,
                retry: {},
                review: { showsReview = true }
            )
            Spacer()
        }
        .background(Color.creamWhite)
        .sheet(isPresented: $showsReview) {
            AutomaticSipRecoveryReviewView(
                state: previewState,
                issues: previewIssues,
                onRetry: {}
            )
            .environment(\.dynamicTypeSize, textSize)
        }
    }
}
#endif
