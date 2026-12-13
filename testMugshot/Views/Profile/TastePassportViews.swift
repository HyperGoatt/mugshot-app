import SwiftUI

enum TastePassportPresentationContext: Equatable {
    case owner
    case viewer(displayName: String)
}

struct TastePassportProjectionSection: View {
    let state: TastePassportLoadState
    let context: TastePassportPresentationContext
    var onRetry: (() -> Void)?

    var body: some View {
        Group {
            switch state {
            case .loading:
                passportStateCard(
                    title: "Loading Taste Passport",
                    message: "Checking for recent patterns.",
                    systemImage: "sparkles",
                    showsProgress: true
                )
                .accessibilityLabel("Loading Taste Passport")

            case .loaded(.hidden):
                unavailableCard

            case .loaded(.insufficient(let visibility)):
                formingCard(visibility: visibility)

            case .loaded(.compatibilityInsufficient):
                compatibilityFormingCard

            case .loaded(.visible(let projection)):
                visibleCard(projection)

            case .failed(let message):
                failedCard(message: message)
            }
        }
        .accessibilityIdentifier("tastePassport.section")
    }

    private func visibleCard(_ projection: TastePassportProjection) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Taste Passport")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                Text(projection.confidenceBand.cautiousLabel)
                    .mugshotDisplay(size: 25)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
            }

            let descriptors = projection.descriptors.map(\.displayLabel)
            Text(descriptors.joined(separator: " · "))
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Taste descriptors: \(descriptors.joined(separator: ", "))")

            Text(projection.summaryDescription)
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Divider().overlay(Color.mugshotLine)

            Label(
                audienceExplanation(for: projection),
                systemImage: projection.visibility.systemImage
            )
            .font(.subheadline.weight(.medium))
            .foregroundColor(.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            Text(
                projection.isCompatibilityPreview
                    ? "This preview uses only sips you can see. It excludes private notes and hidden sips."
                    : "Changing this audience never changes who can see a sip, recipe or private note."
            )
                .font(.footnote)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            explanationLink(
                visibility: projection.visibility,
                isForming: false,
                isCompatibilityPreview: projection.isCompatibilityPreview
            )
        }
        .padding(18)
        .cardStyle()
        .accessibilityElement(children: .contain)
    }

    private var unavailableCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            passportStateHeader(
                title: "Taste Passport unavailable",
                systemImage: "person.crop.circle.badge.questionmark"
            )
            Text("You can’t see this Taste Passport. To protect privacy, Mugshot keeps the reason private.")
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                TastePassportExplanationView(
                    context: context,
                    visibility: nil,
                    isForming: nil,
                    isCompatibilityPreview: false
                )
            } label: {
                Label("About Taste Passports", systemImage: "info.circle")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .foregroundColor(.mugshotSageText)
            .accessibilityHint("Explains what Taste Passports share and protect")
        }
        .padding(18)
        .cardStyle()
        .accessibilityElement(children: .contain)
    }

    private func formingCard(visibility: TastePassportVisibility) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            passportStateHeader(
                title: "Taste Passport is still forming",
                systemImage: "sparkles"
            )
            Text("Mugshot waits for recurring patterns before showing descriptors. Early guesses and exact evidence counts stay hidden.")
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if context == .owner {
                Label(visibility.ownerExplanation, systemImage: visibility.systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.secondaryText)
            }

            explanationLink(
                visibility: visibility,
                isForming: true,
                isCompatibilityPreview: false
            )
        }
        .padding(18)
        .cardStyle()
        .accessibilityElement(children: .contain)
    }

    private var compatibilityFormingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            passportStateHeader(
                title: "Taste Passport is still forming",
                systemImage: "sparkles"
            )
            Text("Mugshot does not have enough recurring patterns in the sips available on this profile yet. Private notes, hidden sips, early guesses, and exact evidence counts stay hidden.")
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .cardStyle()
        .accessibilityElement(children: .contain)
    }

    private func failedCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            passportStateHeader(
                title: "Taste Passport unavailable",
                systemImage: "exclamationmark.arrow.triangle.2.circlepath"
            )
            Text(message)
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let onRetry {
                Button("Try again", action: onRetry)
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Reloads the Taste Passport from Mugshot")
            }
        }
        .padding(18)
        .cardStyle()
    }

    private func passportStateCard(
        title: String,
        message: String,
        systemImage: String,
        showsProgress: Bool
    ) -> some View {
        HStack(spacing: 13) {
            if showsProgress {
                ProgressView().tint(.mugshotSage)
            } else {
                Image(systemName: systemImage)
                    .foregroundColor(.mugshotSage)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.espressoBrown)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .cardStyle()
    }

    private func passportStateHeader(title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .mugshotDisplay(size: 22)
            .foregroundColor(.espressoBrown)
    }

    private func explanationLink(
        visibility: TastePassportVisibility,
        isForming: Bool,
        isCompatibilityPreview: Bool
    ) -> some View {
        NavigationLink {
            TastePassportExplanationView(
                context: context,
                visibility: visibility,
                isForming: isForming,
                isCompatibilityPreview: isCompatibilityPreview
            )
        } label: {
            Label("Why am I seeing this?", systemImage: "info.circle")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .foregroundColor(.mugshotSageText)
        .accessibilityLabel("Why am I seeing this Taste Passport?")
        .accessibilityHint("Explains its audience and evidence protections")
    }

    private func audienceExplanation(for projection: TastePassportProjection) -> String {
        if projection.isCompatibilityPreview {
            switch context {
            case .owner:
                return "You can review this compatibility preview as the Passport owner."
            case .viewer(let displayName):
                return "This preview uses only sips \(displayName) already shares with you."
            }
        }

        let visibility = projection.visibility
        switch context {
        case .owner:
            return visibility.ownerExplanation
        case .viewer(let displayName):
            switch visibility {
            case .everyone:
                return "You can see this because \(displayName) shares their Taste Passport with everyone."
            case .friends:
                return "You can see this because \(displayName) shares their Taste Passport with confirmed friends."
            case .privateOnly:
                return "Mugshot confirmed that you can see this Taste Passport."
            }
        }
    }
}

struct TastePassportExplanationView: View {
    let context: TastePassportPresentationContext
    let visibility: TastePassportVisibility?
    let isForming: Bool?
    let isCompatibilityPreview: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                explanationSection(
                    title: "Why it appears",
                    systemImage: "eye.fill",
                    message: reasonMessage
                )
                explanationSection(
                    title: "How it forms",
                    systemImage: "sparkles",
                    message: formationMessage
                )
                explanationSection(
                    title: "What stays private",
                    systemImage: "lock.shield.fill",
                    message: "A Taste Passport never reveals private notes, exact evidence counts, or the individual sips behind a descriptor."
                )
                explanationSection(
                    title: "A separate audience",
                    systemImage: "person.2.badge.gearshape.fill",
                    message: audienceSeparationMessage
                )
            }
            .padding(20)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(Color.creamWhite)
        .navigationTitle("About Taste Passport")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var reasonMessage: String {
        if isCompatibilityPreview {
            switch context {
            case .owner:
                return "Mugshot built this temporary preview only from your available sip history. It does not claim that a separate Passport audience has been confirmed."
            case .viewer(let displayName):
                return "Mugshot built this temporary preview only from sips \(displayName) already shares with you. It does not reveal or infer a separate Passport audience."
            }
        }

        guard let visibility else {
            return "Mugshot keeps the reason private whenever a Taste Passport is unavailable to you."
        }
        switch context {
        case .owner:
            return "You can always review your own Passport. Its current audience is \(visibility.title), which controls only who else can see it."
        case .viewer(let displayName):
            switch visibility {
            case .everyone:
                return "\(displayName) shares their Taste Passport with everyone on Mugshot."
            case .friends:
                return "\(displayName) shares their Taste Passport with confirmed friends, and Mugshot confirmed that audience includes you."
            case .privateOnly:
                return "Mugshot confirmed that you are allowed to see this Passport without exposing any broader privacy setting."
            }
        }
    }

    private var formationMessage: String {
        if isForming == true {
            return "This Passport has not reached Mugshot’s evidence threshold. It shows no early descriptors, inferred traits, or evidence counts while it forms."
        }
        return "Descriptors reflect patterns that repeat in a journal. They can change as new sips come in."
    }

    private var audienceSeparationMessage: String {
        if isCompatibilityPreview {
            return "The completed Taste Passport has its own audience. A preview never changes who can see any sip, recipe, photo, caption, or private note."
        }
        return "Changing a Taste Passport audience never changes who can see a sip, recipe, photo, caption, or private note."
    }

    private func explanationSection(
        title: String,
        systemImage: String,
        message: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundColor(.espressoBrown)
            Text(message)
                .font(.body)
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TastePassportVisibilitySettingsSection: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var visibility: TastePassportVisibility = .everyone
    @State private var isLoading = true
    @State private var hasLoadedVisibility = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        Section("Taste Passport") {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading audience…")
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Loading Taste Passport audience")
            } else if hasLoadedVisibility {
                MugshotFormPicker(
                    title: "Who can see it", selection: visibilityBinding,
                    selectedTitle: visibility.title
                ) {
                    ForEach(TastePassportVisibility.allCases) { option in
                        Label(option.title, systemImage: option.systemImage)
                            .tag(option)
                    }
                }
                .disabled(isSaving || authModel.authenticatedUser == nil)
                .accessibilityHint("Controls only your Taste Passport audience")

                Label(visibility.ownerExplanation, systemImage: visibility.systemImage)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)

                if isSaving {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Saving audience…")
                    }
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityElement(children: .combine)
                }
            } else {
                Label("Audience unavailable", systemImage: "exclamationmark.triangle.fill")
                    .font(.body.weight(.medium))
                    .foregroundColor(.secondaryText)
            }

            Text("Taste Passports start with Everyone on Mugshot. Changing this audience leaves your sips, recipes, photos, captions and private notes unchanged.")
                .font(.subheadline)
                .foregroundColor(.secondaryText)

            if let errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.roastBrown)
                    Button {
                        Task { await loadVisibility() }
                    } label: {
                        Label("Try again", systemImage: "arrow.clockwise")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHint("Reloads only the Taste Passport audience")
                }
            }
        }
        .task(id: authModel.authenticatedUser?.id) {
            await loadVisibility()
        }
    }

    private var visibilityBinding: Binding<TastePassportVisibility> {
        Binding(
            get: { visibility },
            set: { newVisibility in
                guard newVisibility != visibility, !isSaving else { return }
                let previous = visibility
                visibility = newVisibility
                Task { await saveVisibility(newVisibility, revertingTo: previous) }
            }
        )
    }

    @MainActor
    private func loadVisibility() async {
        isSaving = false
        hasLoadedVisibility = false
        visibility = .everyone
        guard let accountID = authModel.authenticatedUser?.id else {
            isLoading = false
            errorMessage = "Sign in to manage your Taste Passport audience."
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            let loaded = try await TastePassportService(client: client)
                .fetchVisibility(accountID: accountID)
            guard authModel.authenticatedUser?.id == accountID,
                  !Task.isCancelled else { return }
            visibility = loaded
            hasLoadedVisibility = true
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            guard authModel.authenticatedUser?.id == accountID else { return }
            isLoading = false
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func saveVisibility(
        _ newVisibility: TastePassportVisibility,
        revertingTo previousVisibility: TastePassportVisibility
    ) async {
        guard let accountID = authModel.authenticatedUser?.id else {
            visibility = previousVisibility
            errorMessage = "Sign in to change your Taste Passport audience."
            return
        }
        isSaving = true
        errorMessage = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            let confirmed = try await TastePassportService(client: client).setVisibility(
                newVisibility,
                accountID: accountID
            )
            guard authModel.authenticatedUser?.id == accountID else { return }
            visibility = confirmed
            isSaving = false
        } catch is CancellationError {
            return
        } catch {
            guard authModel.authenticatedUser?.id == accountID else { return }
            visibility = previousVisibility
            isSaving = false
            errorMessage = MugshotUserFacingError.message(for: error, context: .account)
        }
    }
}
