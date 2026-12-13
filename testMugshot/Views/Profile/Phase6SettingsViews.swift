import CoreLocation
import SwiftUI
import UIKit

struct PrivacyVisibilitySettingsView: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var cafeVisibility = VisitVisibility.friends.rawValue
    @State private var hasLoadedVisibility = false
    @State private var showsFriendsOnProfile = false
    @State private var hasLoadedProfileVisibility = false
    @State private var isSavingProfileVisibility = false
    @State private var profileVisibilityError: String?

    var body: some View {
        Form {
            Section {
                MugshotFormPicker(
                    title: "Default audience", selection: $cafeVisibility,
                    selectedTitle: cafeVisibility
                ) {
                    Text("Private").tag(VisitVisibility.private.rawValue)
                    Text("Friends").tag(VisitVisibility.friends.rawValue)
                    Text("Everyone").tag(VisitVisibility.everyone.rawValue)
                }
            } header: {
                Text("Cafe sips")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Mugshot remembers your last choice for new cafe sips. Choose “I missed the photo” to continue without a photo.")
                    Text("When signed in, Pour another one uses the cafe visit’s audience. A Private choice can still lead to a public sip.")
                        .foregroundStyle(Color.roastBrown)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                if hasLoadedProfileVisibility {
                    Toggle("Show Friends Mugshots", isOn: Binding(
                        get: { showsFriendsOnProfile },
                        set: { updateProfileVisibility($0) }
                    ))
                    .disabled(isSavingProfileVisibility)
                    .frame(minHeight: 44)
                    if isSavingProfileVisibility {
                        ProgressView("Saving profile visibility…")
                    }
                } else if authModel.authenticatedUser == nil {
                    MugshotFormValue(label: "Show Friends Mugshots", value: "Sign in to check")
                } else if profileVisibilityError == nil {
                    ProgressView("Checking profile visibility…")
                }
                if let profileVisibilityError {
                    Label(profileVisibilityError, systemImage: "exclamationmark.triangle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                }

                Text("Friends sips, including older ones, can appear on your public profile and tagged friends’ public profiles by default. They stay out of Everyone Feed.")
                Text("Turning this off hides Friends sips on your profile only. Tagged friends control their own profiles. Hidden sips stay hidden. Private sips never appear.")
            } header: {
                Text("Public profile")
            }

            Section("Home and Recipe") {
                MugshotFormValue(label: "Saved make", value: "Private")
                Text("Sharing opens a separate post. New posts start with Friends. You can choose Everyone before posting.")
            }
            Section("Journal notes") {
                Text("The Raw note audience covers your sip and place notes together. It starts Private. At review, you can share them with the sip’s audience or a smaller one.")
                Label("Private notes stay out of Feed, sharing and drink analysis. Your Home make notes stay private when you share a sip.", systemImage: "lock.shield")
                    .foregroundStyle(Color.mugshotSageText)
            }

            TastePassportVisibilitySettingsSection()
            Section("Shared-content screening") {
                Text("Mugshot checks shared text for blocked terms. You can report shared posts, photos or profiles for human review. Private journal content is excluded. Mugshot does not send content to OpenAI.")
                Text("Review may delay sharing. Open Shared Content Status to see decisions or request another review.")
            }
        }
        .tint(.mugshotSageText)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Audience Defaults")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: authModel.authenticatedUser?.id) {
            let scope = LocalAccountScope.forUserID(authModel.authenticatedUser?.id)
            cafeVisibility = CafeVisibilityPreferenceStore.shared
                .defaultCafeVisibility(in: scope)
                .rawValue
            hasLoadedVisibility = true
            await loadProfileVisibility()
        }
        .onChange(of: cafeVisibility) { _, rawValue in
            guard hasLoadedVisibility,
                  let visibility = VisitVisibility(rawValue: rawValue) else { return }
            CafeVisibilityPreferenceStore.shared.rememberCafeVisibility(
                visibility,
                in: .forUserID(authModel.authenticatedUser?.id)
            )
        }
    }

    @MainActor
    private func loadProfileVisibility() async {
        hasLoadedProfileVisibility = false
        showsFriendsOnProfile = false
        guard let ownerID = authModel.authenticatedUser?.id else { return }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            let enabled = try await service.publicationPolicy().show_friends
            guard authModel.authenticatedUser?.id == ownerID else { return }
            showsFriendsOnProfile = enabled
            hasLoadedProfileVisibility = true
            profileVisibilityError = nil
        } catch {
            guard authModel.authenticatedUser?.id == ownerID else { return }
            profileVisibilityError = "Mugshot couldn’t check your profile setting. Reopen Audience Defaults to try again."
        }
    }

    private func updateProfileVisibility(_ isEnabled: Bool) {
        guard !isSavingProfileVisibility,
              let ownerID = authModel.authenticatedUser?.id else { return }
        let previousValue = showsFriendsOnProfile
        showsFriendsOnProfile = isEnabled
        isSavingProfileVisibility = true
        profileVisibilityError = nil

        Task { @MainActor in
            defer { isSavingProfileVisibility = false }
            do {
                guard authModel.authenticatedUser?.id == ownerID else { return }
                let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
                let enabled = try await service.setShowsFriendsOnPublicProfile(isEnabled)
                guard authModel.authenticatedUser?.id == ownerID else { return }
                showsFriendsOnProfile = enabled
            } catch {
                guard authModel.authenticatedUser?.id == ownerID else { return }
                showsFriendsOnProfile = previousValue
                profileVisibilityError = "That change wasn’t saved. Please try again."
            }
        }
    }
}

struct FriendsDiscoverabilitySettingsView: View {
    @State private var preferences: PeopleDiscoveryPreferences?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                if isLoading {
                    ProgressView("Loading settings…")
                } else if preferences != nil, errorMessage == nil {
                    Toggle("Let contacts find me by email", isOn: preferenceBinding(\.emailDiscoverable, name: "email"))
                        .frame(minHeight: 44)
                    Toggle("People suggestions", isOn: preferenceBinding(\.suggestionsEnabled, name: "suggestions"))
                        .frame(minHeight: 44)
                    Toggle("Show mutual-friend reasons", isOn: preferenceBinding(\.mutualExplanationsEnabled, name: "mutual_explanations"))
                        .frame(minHeight: 44)
                    if isSaving { ProgressView("Saving…") }
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                    Text("Reopen Friend Discovery to check your choices.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
            } header: {
                Text("Discovery")
            } footer: {
                Text("Letting people find you by email is optional. You can still invite a contact when it’s off.")
            }

            Section("How suggestions work") {
                Text("Suggestions use shared Mugshots you can see, mutual friends, recent visible interactions and shared cafe lists.")
                Text("Private sips, private lists, contact names, phone numbers and other people’s address books stay hidden.")
            }
            Section("Invitations") {
                Text("Choosing a contact prepares one message on your device. Mugshot never uploads the phone number. You decide whether to tap Send in Messages.")
            }
        }
        .tint(.mugshotSageText)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Friend Discovery")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .disabled(isLoading || isSaving)
    }

    private func preferenceBinding(
        _ keyPath: WritableKeyPath<PeopleDiscoveryPreferences, Bool>,
        name: String
    ) -> Binding<Bool> {
        Binding(
            get: { preferences?[keyPath: keyPath] ?? false },
            set: { value in
                guard var updated = preferences else { return }
                updated[keyPath: keyPath] = value
                preferences = updated
                Task { await save(updated, preference: name, enabled: value) }
            }
        )
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            preferences = try await service().preferences()
            errorMessage = nil
        } catch {
            errorMessage = "Mugshot couldn’t load your discovery settings."
        }
    }

    @MainActor
    private func save(
        _ updated: PeopleDiscoveryPreferences,
        preference: String,
        enabled: Bool
    ) async {
        isSaving = true
        defer { isSaving = false }
        do {
            preferences = try await service().savePreferences(updated)
            errorMessage = nil
            MugshotAnalytics.shared.capture(.peopleDiscoveryPreferenceChanged(
                preference: preference, enabled: enabled, outcome: "success"
            ))
        } catch {
            MugshotAnalytics.shared.capture(.peopleDiscoveryPreferenceChanged(
                preference: preference, enabled: enabled, outcome: "failed"
            ))
            errorMessage = "That setting wasn’t saved. Your previous preference is still in effect."
            await load()
        }
    }

    private func service() throws -> PeopleDiscoveryService {
        PeopleDiscoveryService(client: try SupabaseClientProvider.shared.client())
    }
}

struct MapLocationSettingsView: View {
    @ObservedObject var dataManager: DataManager
    @AppStorage(DistanceUnitPreference.storageKey) private var distanceUnit = DistanceUnitPreference.automatic.rawValue

    var body: some View {
        Form {
            Section("Distance") {
                MugshotFormPicker(
                    title: "Distance units", selection: $distanceUnit,
                    selectedTitle: DistanceUnitPreference.stored(distanceUnit).menuTitle()
                ) {
                    ForEach(DistanceUnitPreference.allCases) { preference in
                        Text(preference.menuTitle()).tag(preference.rawValue)
                    }
                }
            }
            Section("Location") {
                MugshotFormValue(label: "Permission", value: permissionLabel)
                Text("Location is requested only when you ask for nearby cafes or center the Map. Search remains available without it.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Map and Location")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var permissionLabel: String {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: "Allowed"
        case .denied: "Denied"
        case .restricted: "Restricted"
        case .notDetermined: "Not requested"
        @unknown default: "Unavailable"
        }
    }
}

struct AppearanceAccessibilitySettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("MugshotSettings.haptics.v1") private var haptics = true

    var body: some View {
        Form {
            Section("Appearance") {
                MugshotFormValue(label: "Color scheme", value: "Warm light")
                MugshotFormValue(label: "Photo legibility", value: "Automatic")
            }
            Section("Accessibility") {
                Toggle("Rating haptics", isOn: $haptics)
                    .frame(minHeight: 44)
                MugshotFormValue(label: "Reduce Motion", value: reduceMotion ? "On" : "Off")
                MugshotFormValue(label: "Text size", value: "Follows iOS")
                Text("Change text size, VoiceOver, contrast and Reduce Motion in iOS Settings under Accessibility.")
            }
        }
        .tint(.mugshotSageText)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Display and Accessibility")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DataOwnershipSettingsView: View {
    @ObservedObject var dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var exportPackage: OwnerDataExportPackage?
    @State private var preparedExportDirectory: URL?
    @State private var isPreparingExport = false
    @State private var exportError: String?
    @State private var showDeleteConfirmation = false
    @State private var deletionVerification: AccountDeletionVerificationContext?
    @State private var isRetrying = false

    var body: some View {
        let snapshot = SyncHealthSnapshot(userID: authModel.authenticatedUser?.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(snapshot.title, systemImage: snapshot.systemImage)
                        .font(.headline)
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityAddTraits(.isHeader)
                    Text(snapshot.detail)
                        .font(.body)
                        .foregroundStyle(Color.roastBrown)
                    if snapshot.pendingItemCount > 0 {
                        Button(isRetrying ? "Retrying…" : "Retry cloud work") { retryCloudWork() }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(isRetrying)
                        Text("Retry checks photo cleanup and drink analysis. To review unfinished saves, open Log a Sip.")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                    }
                }
                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Export your data")
                        .mugshotDisplay(size: 26)
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityAddTraits(.isHeader)
                    Text("Get a machine-readable copy of your journal, recipes, Taste Passport evidence, saved and shared lists, preferences, pending MugShots, photo references and available photos.")
                        .foregroundStyle(Color.roastBrown)
                    Label("The export also includes private notes, social and safety receipts and appeal statements. Share it carefully.", systemImage: "lock")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                    Button {
                        prepareExport()
                    } label: {
                        Text(isPreparingExport ? "Preparing export…" : "Prepare Mugshot export")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isPreparingExport)
                    if let exportPackage {
                        Text("Packaged \(exportPackage.packagedMediaCount) media files. \(exportPackage.unavailableMediaCount) unavailable files remain listed by reference in the JSON export.")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                        if exportPackage.completeness == .partial {
                            Text("Partial export. Missing \(exportPackage.omittedCollections.joined(separator: ", ")).")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.espressoBrown)
                        }
                    }
                    if let exportError {
                        Label(exportError, systemImage: "exclamationmark.circle")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.espressoBrown)
                    }
                }
                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Account")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Button {
                        Task { await authModel.signOut(dataManager: dataManager) }
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Text("Deleting your account permanently removes your journal. You’ll need to verify your identity first.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .padding(.top, 8)
                    Button(role: .destructive) { showDeleteConfirmation = true } label: {
                        Label("Delete Account", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .background(Color.creamWhite)
        .navigationTitle("Data and account")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $exportPackage, onDismiss: discardPreparedExport) { package in
            ActivityShareView(items: package.shareURLs)
        }
        .sheet(item: $deletionVerification) { context in
            AccountDeletionVerificationView(
                context: context,
                dataManager: dataManager
            )
            .environmentObject(authModel)
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, _ in
            discardPreparedExport()
            showDeleteConfirmation = false
            deletionVerification = nil
        }
        .alert("Delete your account?", isPresented: $showDeleteConfirmation) {
            Button("Verify and Delete", role: .destructive) {
                deletionVerification = authModel.authenticatedUser.map {
                    AccountDeletionVerificationContext(user: $0)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You’ll verify with a fresh sign-in before anything is deleted. Deletion permanently removes your account and journal, then finishes stored-photo cleanup. Limited safety and deletion receipts may remain to prevent abuse and prove completion. This can’t be undone.")
        }
    }

    private func prepareExport() {
        guard let expectedAccountID = authModel.authenticatedUser?.id,
              let client = try? SupabaseClientProvider.shared.client() else {
            exportError = "Mugshot could not connect to your journal."
            return
        }
        discardPreparedExport()
        isPreparingExport = true
        exportError = nil
        Task {
            do {
                let prepared = try await OwnerDataExportService(client: client).prepareExport()
                guard authModel.authenticatedUser?.id == expectedAccountID else {
                    try? FileManager.default.removeItem(at: prepared.directoryURL)
                    isPreparingExport = false
                    return
                }
                preparedExportDirectory = prepared.directoryURL
                exportPackage = prepared
            } catch {
                guard authModel.authenticatedUser?.id == expectedAccountID else {
                    isPreparingExport = false
                    return
                }
                exportError = "Mugshot couldn’t prepare the export. Your journal is unchanged—please try again."
            }
            isPreparingExport = false
        }
    }

    private func discardPreparedExport() {
        let directory = preparedExportDirectory ?? exportPackage?.directoryURL
        exportPackage = nil
        preparedExportDirectory = nil
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func retryCloudWork() {
        guard let userID = authModel.authenticatedUser?.id,
              let client = try? SupabaseClientProvider.shared.client() else { return }
        isRetrying = true
        Task {
            await VisitDeletionService(client: client).retryPendingMediaCleanup(userId: userID)
            await DrinkAnalysisService(client: client).retryPendingAnalyses(userId: userID)
            isRetrying = false
        }
    }
}

struct SyncHealthSnapshot: Equatable {
    let draftCount: Int
    let pendingSubmissionCount: Int
    let analysisRetryCount: Int
    let mediaCleanupCount: Int
    let localReadIssueCount: Int

    init(
        userID: UUID?,
        draftStore: SipDraftStore = .shared,
        pendingStore: PendingVisitSubmissionStore = .shared
    ) {
        let draftReport = draftStore.readReport(in: .forUserID(userID))
        draftCount = draftReport.drafts.count
        var readIssueCount = draftReport.issues.count
        guard let userID else {
            pendingSubmissionCount = 0
            analysisRetryCount = 0
            mediaCleanupCount = 0
            localReadIssueCount = readIssueCount
            return
        }
        do {
            pendingSubmissionCount = try pendingStore.loadAll(userId: userID).count
        } catch {
            pendingSubmissionCount = 0
            readIssueCount += 1
        }
        analysisRetryCount = DrinkAnalysisRetryStore.shared.pendingVisitIDs(userId: userID).count
        mediaCleanupCount = VisitMediaCleanupStore.shared.pendingPaths(userId: userID).count
        localReadIssueCount = readIssueCount
    }

    var pendingItemCount: Int { pendingSubmissionCount + analysisRetryCount + mediaCleanupCount }
    var hasLocalReadIssues: Bool { localReadIssueCount > 0 }
    var systemImage: String {
        if hasLocalReadIssues { return "exclamationmark.triangle.fill" }
        return pendingItemCount == 0 ? "internaldrive" : "arrow.triangle.2.circlepath.icloud.fill"
    }
    var title: String {
        if hasLocalReadIssues { return "Local journal data needs attention" }
        return pendingItemCount == 0
            ? "No pending work on this device"
            : "Some journal work is pending"
    }
    var detail: String {
        let drafts = draftCount == 1 ? "1 local draft" : "\(draftCount) local drafts"
        if hasLocalReadIssues {
            let verb = draftCount == 1 ? "is" : "are"
            return "Mugshot couldn’t verify every local draft or protected MugShot. Stored data was left unchanged. Reopen the app and try again. If the issue continues, keep Mugshot installed for recovery. \(drafts) \(verb) readable."
        }
        let draftLine = draftCount == 0
            ? "No local drafts."
            : "\(drafts) \(draftCount == 1 ? "stays" : "stay") on this device until you save or discard \(draftCount == 1 ? "it" : "them")."
        guard pendingItemCount > 0 else {
            return "\(draftLine) Mugshot checks this device for unfinished saves, photo cleanup and drink analysis. It can’t confirm the latest cloud changes."
        }
        var items = [String]()
        if pendingSubmissionCount > 0 {
            items.append(pendingSubmissionCount == 1 ? "1 unfinished save" : "\(pendingSubmissionCount) unfinished saves")
        }
        if analysisRetryCount > 0 {
            items.append(analysisRetryCount == 1 ? "1 drink analysis" : "\(analysisRetryCount) drink analyses")
        }
        if mediaCleanupCount > 0 {
            items.append(mediaCleanupCount == 1 ? "1 photo cleanup" : "\(mediaCleanupCount) photo cleanups")
        }
        return "\(items.formatted(.list(type: .and))). \(draftLine)"
    }
}

private struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
