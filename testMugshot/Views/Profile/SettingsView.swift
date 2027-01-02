//
//  SettingsView.swift
//  testMugshot
//

import AuthenticationServices
import SwiftUI
import UIKit

struct AccountDeletionVerificationContext: Identifiable, Equatable {
    let accountID: UUID
    let email: String?
    let providers: Set<MugshotAuthProvider>

    private init(
        accountID: UUID,
        email: String?,
        providers: Set<MugshotAuthProvider>
    ) {
        self.accountID = accountID
        self.email = email
        self.providers = providers
    }

    init(user: AuthenticatedUser) {
        self.init(
            accountID: user.id,
            email: user.email,
            providers: user.providers
        )
    }

    var id: UUID { accountID }

    var canVerifyWithPassword: Bool {
        providers.contains(.email) || (providers.isEmpty && email != nil)
    }

    var canVerifyWithApple: Bool {
        providers.contains(.apple) || providers.isEmpty
    }

    var canVerifyWithGoogle: Bool {
        providers.contains(.google)
    }

    var verificationMethodCount: Int {
        [canVerifyWithPassword, canVerifyWithApple, canVerifyWithGoogle]
            .filter { $0 }
            .count
    }

    var accountLabel: String {
        if let email, !email.isEmpty { return email }
        if canVerifyWithGoogle { return "Google account" }
        if canVerifyWithApple { return "Apple account" }
        return "Mugshot account"
    }
}

enum SettingsDestination: CaseIterable {
    case about
    case privacy
    case terms
    case support

    var detail: String {
        switch self {
        case .about:
            return "Your personal coffee memory book."
        case .privacy:
            return "Your journal content is connected to your account so it can stay with you across devices."
        case .terms:
            return "Use Mugshot respectfully and only share content you have the right to use."
        case .support:
            return "Get help with your account, privacy, or the app."
        }
    }

    var externalURL: URL? {
        switch self {
        case .privacy:
            return URL(string: "https://mugshotapp.co/privacy")
        case .terms:
            return URL(string: "https://mugshotapp.co/terms")
        case .support:
            return URL(string: "mailto:support@mugshot.app")
        case .about:
            return nil
        }
    }
}

struct SettingsView: View {
    @ObservedObject var dataManager: DataManager
    @Environment(\.dynamicTypeSize) private var textSize
    var scrollToNotifications = false
    var notificationCoordinator: NotificationGroupsCoordinator = .shared
    var notificationAccountID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var showDeleteConfirmation = false
    @State private var deletionVerification: AccountDeletionVerificationContext?
    @State private var copiedSupportEmail = false
    @AppStorage(DistanceUnitPreference.storageKey) private var distanceUnitPreferenceRaw = DistanceUnitPreference.automatic.rawValue
#if DEBUG
    @State private var showsLogASipV3Lab = false
    @AppStorage(SipComposerExperience.storageKey) private var sipComposerExperienceRaw = SipComposerExperience.defaultExperience.rawValue
    @AppStorage(RoadmapFeatureFlags.phase2CanonicalJournal) private var phase2CanonicalJournal = true
    @AppStorage(RoadmapFeatureFlags.phase3ExplainableTasteGraph) private var phase3ExplainableTasteGraph = true
    @AppStorage(RoadmapFeatureFlags.phase4LightweightFriends) private var phase4LightweightFriends = true
    @AppStorage(RoadmapFeatureFlags.phase5Reflections) private var phase5Reflections = true
    @AppStorage(RoadmapFeatureFlags.phase6OwnershipAndSystemEntry) private var phase6OwnershipAndSystemEntry = true
#endif

    private let privacyURL = URL(string: "https://mugshotapp.co/privacy")!
    private let termsURL = URL(string: "https://mugshotapp.co/terms")!
    private let supportEmail = "support@mugshot.app"

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header

                        if usesPhase6Settings {
                            phase6SettingsHub
                        } else {
                            preferencesSection
                            notificationsSection
                            helpLegalSection
                            accountSection
                        }

#if DEBUG
                        developerSection
#endif

                        Text(versionText)
                            .font(.footnote)
                            .foregroundColor(.roastBrown)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .background(Color.creamWhite)
                .onAppear {
                    if scrollToNotifications {
                        DispatchQueue.main.async { proxy.scrollTo("notification-settings-section", anchor: .top) }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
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
            .sheet(item: $deletionVerification) { context in
                AccountDeletionVerificationView(
                    context: context,
                    dataManager: dataManager
                )
                .environmentObject(authModel)
            }
            .onChange(of: authModel.authenticatedUser?.id) { _, accountID in
                if accountID == nil {
                    deletionVerification = nil
                    dismiss()
                }
            }
        }
#if DEBUG
        .fullScreenCover(isPresented: $showsLogASipV3Lab) {
            NavigationStack {
                LogASipV3LabView()
            }
        }
#endif
    }

    private var usesPhase6Settings: Bool {
#if DEBUG
        phase6OwnershipAndSystemEntry
#else
        true
#endif
    }

    private var phase6SettingsHub: some View {
        VStack(alignment: .leading, spacing: 24) {
            settingsGroup("Account") {
                if let profile = authModel.profile {
                    NavigationLink {
                        EditProfileView(profile: profile, dataManager: dataManager)
                    } label: {
                        settingsRow("Edit Profile", systemImage: "person.crop.circle")
                    }
                    Divider().padding(.leading, 52)
                }
                NavigationLink {
                    DataOwnershipSettingsView(dataManager: dataManager).environmentObject(authModel)
                } label: {
                    settingsRow("Account and Sign In", systemImage: "person.badge.key.fill")
                }
                Divider().padding(.leading, 52)
                NavigationLink {
                    DataOwnershipSettingsView(dataManager: dataManager).environmentObject(authModel)
                } label: {
                    settingsRow("Data and Cloud Health", systemImage: "externaldrive.badge.icloud")
                }
            }

            settingsGroup("Journal and privacy") {
                NavigationLink {
                    CapturePreferencesView(allowsSkipping: false).environmentObject(authModel)
                } label: {
                    settingsRow("Coffee Preferences", systemImage: "slider.horizontal.3")
                }
                Divider().padding(.leading, 52)
                NavigationLink { PrivacyVisibilitySettingsView() } label: {
                    settingsRow("Audience Defaults", systemImage: "lock.shield.fill")
                }
                Divider().padding(.leading, 52)
                NavigationLink { FriendsDiscoverabilitySettingsView() } label: {
                    settingsRow("Friend Discovery", systemImage: "person.2.fill")
                }
            }

            settingsGroup("Safety") {
                NavigationLink {
                    ContentScreeningView()
                        .environmentObject(authModel)
                } label: {
                    settingsRow("Shared Content Status", systemImage: "text.badge.checkmark")
                }
                Divider().padding(.leading, 52)
                NavigationLink {
                    EnforcementCenterView()
                        .environmentObject(authModel)
                } label: {
                    settingsRow("Safety and Account Status", systemImage: "checkmark.shield.fill")
                }
                Divider().padding(.leading, 52)
                NavigationLink {
                    BlockedUsersSettingsView(dataManager: dataManager)
                        .environmentObject(authModel)
                } label: {
                    settingsRow("Blocked Accounts", systemImage: "hand.raised.fill")
                }
            }

            settingsGroup("App") {
                NavigationLink { MapLocationSettingsView(dataManager: dataManager) } label: {
                    settingsRow("Map and Location", systemImage: "location.fill")
                }
                Divider().padding(.leading, 52)
                NavigationLink { AppearanceAccessibilitySettingsView() } label: {
                    settingsRow("Display and Accessibility", systemImage: "textformat.size")
                }
            }

            notificationsSection

            settingsGroup("Help and policies") {
                helpLegalRows
            }
        }
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.roastBrown)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            VStack(spacing: 0) { content() }
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.card))
        }
    }

    private var helpLegalSection: some View {
        VStack(spacing: 0) { helpLegalRows }.cardStyle()
    }

    @ViewBuilder
    private var helpLegalRows: some View {
        #if DEBUG
        if CafeBranchIndex.resource != nil {
            NavigationLink { CafeDataNotices() } label: {
                settingsRow("Cafe data licenses", systemImage: "doc.text")
            }
            Divider().padding(.leading, 52)
        }
        if CafePlaces.enabled {
            NavigationLink { CafePlaceTour(dataManager: dataManager) } label: {
                settingsRow("Cafe field trip", systemImage: "cup.and.saucer")
            }
            Divider().padding(.leading, 52)
        }
        #endif
        NavigationLink { AboutMugshotView() } label: {
            settingsRow("About Mugshot", systemImage: "info.circle")
        }
        Divider().padding(.leading, 52)
        NavigationLink {
            PolicyDocumentView(title: "Privacy", subtitle: "How Mugshot handles your journal.", url: privacyURL, sections: PrivacyDocument.sections)
        } label: {
            settingsRow("Privacy", systemImage: "hand.raised.fill")
        }
        Divider().padding(.leading, 52)
        NavigationLink {
            PolicyDocumentView(title: "Terms", subtitle: "The ground rules for Mugshot.", url: termsURL, sections: TermsDocument.sections)
        } label: {
            settingsRow("Terms", systemImage: "doc.text.fill")
        }
        Divider().padding(.leading, 52)
        NavigationLink {
            SupportView(supportEmail: supportEmail, didCopy: $copiedSupportEmail)
        } label: {
            settingsRow("Support and Feedback", systemImage: "envelope.fill")
        }
    }

    private var header: some View {
        Text("Settings")
            .mugshotDisplay(size: 32)
            .foregroundColor(.espressoBrown)
            .accessibilityAddTraits(.isHeader)
    }

    private var preferencesSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "ruler")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Distance Units")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Used across Map and Discover")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }

                Spacer(minLength: 8)

                Picker("Distance Units", selection: distanceUnitPreferenceBinding) {
                    ForEach(DistanceUnitPreference.allCases) { preference in
                        Text(preference.menuTitle()).tag(preference)
                    }
                }
                .pickerStyle(.menu)
                .tint(.mugshotSage)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().padding(.leading, 60)

            NavigationLink {
                CapturePreferencesView(allowsSkipping: false)
                    .environmentObject(authModel)
            } label: {
                settingsRow("Coffee Preferences", systemImage: "slider.horizontal.3")
            }
        }
        .cardStyle()
    }

    private var notificationsSection: some View {
        settingsGroup("Notifications") {
            NotificationControlsView(coordinator: notificationCoordinator, accountID: notificationAccountID)
        }
        .id("notification-settings-section")
    }

    private var distanceUnitPreferenceBinding: Binding<DistanceUnitPreference> {
        Binding(
            get: { DistanceUnitPreference.stored(distanceUnitPreferenceRaw) },
            set: { distanceUnitPreferenceRaw = $0.rawValue }
        )
    }

    private var reflectionsEnabled: Bool {
#if DEBUG
        phase5Reflections
#else
        true
#endif
    }

#if DEBUG
    private var developerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Developer")
                .font(.system(size: 12, weight: .bold))
                .tracking(0.8)
                .foregroundColor(.tertiaryText)

            NavigationLink {
                SocialShareCheckSettings()
            } label: {
                settingsRow("Share check", systemImage: "checklist")
            }
            .accessibilityIdentifier("social.checkSettings")
            Divider().padding(.leading, 46)

            NavigationLink {
                MugsyReminderStudioView()
            } label: {
                settingsRow("Mugsy Reminder Studio", systemImage: "bell.and.waves.left.and.right")
            }
            .accessibilityIdentifier("mugsy.studio.open")
            Divider().padding(.leading, 46)

            Button {
                showsLogASipV3Lab = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "rectangle.stack.badge.play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.mugshotSage)
                        .frame(width: 34, height: 34)
                        .background(Color.mugshotSage.opacity(0.16))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Log a Sip V3 UI Lab")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.espressoBrown)
                        Text("Five-screen visual prototype with fixture data")
                            .font(.system(size: 12))
                            .foregroundColor(.tertiaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 46)

            NavigationLink {
                MugsyStudioView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.square.filled.and.at.rectangle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.mugshotSage)
                        .frame(width: 34, height: 34)
                        .background(Color.mugshotSage.opacity(0.16))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mugsy Studio")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.espressoBrown)
                        Text("Canonical model sheet and identity checks")
                            .font(.system(size: 12))
                            .foregroundColor(.tertiaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 46)

            NavigationLink {
                MotionLabView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg.rectangle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.mugshotSage)
                        .frame(width: 34, height: 34)
                        .background(Color.mugshotSage.opacity(0.16))
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Motion Lab")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.espressoBrown)
                        Text("Mugsy reactions, refresh, camera, ritual, and saved celebrations")
                            .font(.system(size: 12))
                            .foregroundColor(.tertiaryText)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Sip Composer")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Switch without losing the active draft")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }

                Spacer(minLength: 8)

                Picker("Sip Composer", selection: sipComposerExperienceBinding) {
                    ForEach(SipComposerExperience.allCases) { experience in
                        Text(experience.title).tag(experience)
                    }
                }
                .pickerStyle(.menu)
                .tint(.mugshotSage)
            }

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Phase 2 Journal")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Calendar, map, drafts, tags, and memory tools")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }

                Spacer(minLength: 8)

                Toggle("Phase 2 Journal", isOn: $phase2CanonicalJournal)
                    .labelsHidden()
                    .tint(.mugshotSage)
            }

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Phase 3 Taste Graph")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Evidence, corrections, and Your Mix reasons")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }

                Spacer(minLength: 8)

                Toggle("Phase 3 Taste Graph", isOn: $phase3ExplainableTasteGraph)
                    .labelsHidden()
                    .tint(.mugshotSage)
            }

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "person.2.badge.gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Phase 4 Friends")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Shared lists, recommendations, and reactions")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }

                Spacer(minLength: 8)

                Toggle("Phase 4 Friends", isOn: $phase4LightweightFriends)
                    .labelsHidden()
                    .tint(.mugshotSage)
            }

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Phase 5 Reflections")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Monthly memories, milestones, and recap controls")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }
                Spacer(minLength: 8)
                Toggle("Phase 5 Reflections", isOn: $phase5Reflections)
                    .labelsHidden()
                    .tint(.mugshotSage)
            }

            Divider().padding(.leading, 46)

            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.icloud")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.mugshotSage)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Phase 6 Ownership")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.espressoBrown)
                    Text("Settings, export, accessibility, and system entry")
                        .font(.system(size: 12))
                        .foregroundColor(.tertiaryText)
                }
                Spacer(minLength: 8)
                Toggle("Phase 6 Ownership", isOn: $phase6OwnershipAndSystemEntry)
                    .labelsHidden()
                    .tint(.mugshotSage)
            }
        }
        .padding(14)
        .cardStyle()
    }

    private var sipComposerExperienceBinding: Binding<SipComposerExperience> {
        Binding(
            get: { SipComposerExperience(rawValue: sipComposerExperienceRaw) ?? .defaultExperience },
            set: { sipComposerExperienceRaw = $0.rawValue }
        )
    }
#endif

    private var accountSection: some View {
        VStack(spacing: 12) {
            if let error = authModel.profileUpdateError {
                Text(error)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.sandBeige.opacity(0.58))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                Task {
                    await authModel.signOut(dataManager: dataManager)
                    dismiss()
                }
            } label: {
                Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(authModel.status == .working)

            Button(role: .destructive) {
                authModel.clearProfileUpdateError()
                showDeleteConfirmation = true
            } label: {
                Label("Delete Account", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .tint(.red)
            .disabled(authModel.status == .working)
        }
    }

    private func settingsRow(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            if !textSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .font(.body.weight(.medium))
                    .foregroundColor(.mugshotSageText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.body)
                .foregroundColor(.espressoBrown)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.roastBrown)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Mugshot \(version) (\(build))"
    }
}

private struct AboutMugshotView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image("MugshotAppIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text("Mugshot")
                    .accessibilityAddTraits(.isHeader)
                    .mugshotDisplay(size: 34)
                    .foregroundColor(.espressoBrown)

                Text("Mugshot is a personal coffee memory book. Save the drinks you loved, the cafes worth returning to, and the details that make each sip yours.")
                    .font(.body)
                    .foregroundColor(.roastBrown)

                Text("Photo-backed visits, private notes, and saved cafes are tied to your Mugshot account so they stay with you across devices.")
                    .font(.subheadline)
                    .foregroundColor(.roastBrown)

                CafePlacesNotice()
            }
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .background(Color.creamWhite)
        .navigationTitle("About Mugshot")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SupportView: View {
    let supportEmail: String
    @Binding var didCopy: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Need a hand?")
                    .mugshotDisplay(size: 30)
                    .foregroundColor(.espressoBrown)

                Text("Email us for account, privacy, or beta support. If Mail is not set up on this device, copy the address and use the email app you prefer.")
                    .font(.body)
                    .foregroundColor(.roastBrown)

                Text(supportEmail)
                    .font(.body.weight(.semibold))
                    .foregroundColor(.espressoBrown)
                    .textSelection(.enabled)

                Link(destination: URL(string: "mailto:\(supportEmail)")!) {
                    Label("Email Support", systemImage: "envelope.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    UIPasteboard.general.string = supportEmail
                    didCopy = true
                } label: {
                    Label("Copy Email Address", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                if didCopy {
                    Label("Support email copied", systemImage: "checkmark")
                        .font(.subheadline)
                        .foregroundStyle(Color.mugshotSageText)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .background(Color.creamWhite)
        .navigationTitle("Support")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PolicyDocumentView: View {
    let title: String
    let subtitle: String
    let url: URL
    let sections: [(String, String)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(subtitle)
                    .font(.body)
                    .foregroundColor(.roastBrown)

                ForEach(sections, id: \.0) { section in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(section.0)
                            .accessibilityAddTraits(.isHeader)
                            .font(.headline.weight(.bold))
                            .foregroundColor(.espressoBrown)
                        Text(section.1)
                            .font(.subheadline)
                            .foregroundColor(.roastBrown)
                    }
                }

                Link(destination: url) {
                    Label("Read the full \(title.lowercased()) policy", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(20)
        }
        .background(Color.creamWhite)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AccountDeletionVerificationView: View {
    let context: AccountDeletionVerificationContext
    @ObservedObject var dataManager: DataManager

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var authModel: AppAuthModel
    @FocusState private var passwordIsFocused: Bool
    @State private var password = ""
    @State private var appleNonce: String?
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "person.badge.shield.checkmark.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundColor(.roastBrown)
                            .accessibilityHidden(true)
                        Text("Verify it’s you")
                            .mugshotDisplay(size: 30)
                            .foregroundColor(.espressoBrown)
                        Text("Verifying below permanently deletes this account and its journal. Choose Cancel to keep your account.")
                            .font(.subheadline)
                            .foregroundColor(.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Account to delete")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.roastBrown)
                            .accessibilityAddTraits(.isHeader)

                        HStack(spacing: 10) {
                            Image(systemName: "lock.fill")
                                .foregroundColor(.mugshotSage)
                                .accessibilityHidden(true)
                            Text(context.accountLabel)
                                .font(.body.weight(.semibold))
                                .foregroundColor(.espressoBrown)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Color.sandBeige.opacity(0.58))
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: DesignSystem.Radius.control,
                                style: .continuous
                            )
                        )
                        .privacySensitive()
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Locked account, \(context.accountLabel)")
                    }

                    if context.canVerifyWithPassword,
                       let email = context.email,
                       !email.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Password")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.espressoBrown)
                            SecureField("Password for \(email)", text: $password)
                                .textContentType(.password)
                                .submitLabel(.continue)
                                .mugshotEditableFormField(focus: $passwordIsFocused)
                                .privacySensitive()
                                .accessibilityIdentifier("accountDeletionPassword")
                                .onSubmit(submitPassword)

                            Button(role: .destructive, action: submitPassword) {
                                HStack(spacing: 8) {
                                    if isWorking {
                                        ProgressView()
                                            .tint(.red)
                                    }
                                    Label("Verify and Delete Account", systemImage: "trash")
                                        .foregroundColor(.red)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(!canSubmitPassword)
                            .accessibilityHint("Permanently deletes the locked account after a fresh sign-in")
                        }

                    }

                    if context.verificationMethodCount > 1 {
                        Text("Or use another sign-in method")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .frame(maxWidth: .infinity)
                    }

                    if context.canVerifyWithGoogle {
                        MugshotGoogleSignInButton(
                            title: "Verify with Google",
                            isDisabled: isWorking
                        ) {
                            performDeletion {
                                await authModel.deleteAccountWithGoogle(
                                    dataManager: dataManager
                                )
                            }
                        }
                        .accessibilityHint("Verifies this account and then permanently deletes it")
                    }

                    if context.canVerifyWithApple {
                        SignInWithAppleButton(.continue) { request in
                            prepareAppleRequest(request)
                        } onCompletion: { result in
                            handleAppleAuthorization(result)
                        }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 50)
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: DesignSystem.Radius.control,
                                style: .continuous
                            )
                        )
                        .disabled(isWorking)
                        .accessibilityHint("Verifies this account and then permanently deletes it")
                    }

                    if let message {
                        Text(message)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.espressoBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.07))
                            .clipShape(
                                RoundedRectangle(
                                    cornerRadius: DesignSystem.Radius.control,
                                    style: .continuous
                                )
                            )
                            .accessibilityIdentifier("accountDeletionError")
                    }

                    Text("Nothing is deleted if verification is canceled, expires, uses another account, or cannot be confirmed. Mugshot does not store the password or provider credential used for this check.")
                        .font(.footnote)
                        .foregroundColor(.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaPadding(.bottom, DesignSystem.Space.xxl)
            .mugshotKeyboardControls()
            .background(Color.creamWhite)
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .onChange(of: authModel.authenticatedUser?.id) { _, accountID in
            if accountID == nil {
                dismiss()
            } else if accountID != context.accountID {
                message = "The signed-in account changed. Nothing was deleted."
            }
        }
    }

    private var canSubmitPassword: Bool {
        password.count >= 6 && !isWorking
    }

    private func submitPassword() {
        guard canSubmitPassword else { return }
        let submittedPassword = password
        password = ""
        performDeletion {
            await authModel.deleteAccount(
                password: submittedPassword,
                dataManager: dataManager
            )
        }
    }

    private func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        do {
            let nonce = try AppleSignInNonce.random()
            appleNonce = nonce
            message = nil
            request.requestedScopes = [.email]
            request.nonce = AppleSignInNonce.sha256(nonce)
        } catch {
            appleNonce = nil
            message = "Mugshot couldn’t prepare Apple verification. Nothing was deleted. Try again."
        }
    }

    private func handleAppleAuthorization(
        _ result: Result<ASAuthorization, Error>
    ) {
        switch result {
        case .failure(let error):
            appleNonce = nil
            if (error as? ASAuthorizationError)?.code == .canceled {
                message = "Verification was canceled. Nothing was deleted."
            } else {
                message = "Apple verification couldn’t be completed. Nothing was deleted. Try again."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = appleNonce else {
                appleNonce = nil
                message = "Apple verification returned an invalid credential. Nothing was deleted. Try again."
                return
            }
            appleNonce = nil
            performDeletion {
                await authModel.deleteAccountWithApple(
                    idToken: idToken,
                    nonce: nonce,
                    authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
                    dataManager: dataManager
                )
            }
        }
    }

    private func performDeletion(
        _ operation: @escaping () async -> Bool
    ) {
        guard !isWorking else { return }
        isWorking = true
        message = nil
        passwordIsFocused = false
        Task {
            let deleted = await operation()
            isWorking = false
            if deleted {
                dismiss()
            } else if authModel.authenticatedUser?.id == context.accountID {
                message = accountDeletionFailureMessage
            }
        }
    }

    private var accountDeletionFailureMessage: String {
        if let profileUpdateError = authModel.profileUpdateError {
            return profileUpdateError
        }
        switch authModel.status {
        case .sessionUnavailable(let message),
             .failed(let message),
             .signedOut(let message?):
            return message
        default:
            return "Mugshot couldn’t complete account deletion. Nothing unconfirmed was cleared; try again or contact support."
        }
    }
}

private enum PrivacyDocument {
    static let sections = [
        ("Effective date", "This summary applies to the current Mugshot app release. The full, current policy is always available from the link below."),
        ("What Mugshot stores", "Mugshot stores your profile, journal, photos, private notes, ratings, recipes, saved cafes and lists, social interactions, activity history, and safety reports to provide the app."),
        ("How it is used", "Your information keeps your journal in sync and shows each post, recipe, list, and social interaction only to its permitted audience. Private journal notes are not used as social copy."),
        ("Cafe details", "Opening full cafe details can send a public business name and address or place ID to Google. Find on Google sends the text you submit. The development app can remember choices on this device. Signed-in matching and explicit reports use location IDs with Mugshot. Google may process network and device information. Your private notes and journal are excluded. See About Mugshot for Google’s terms and privacy policy."),
        ("Optional reminders", "If you choose Mugsy reminders, Mugshot uses minimal save times, reminder choices, and recent app activity to choose useful moments and avoid sending too much. Private notes, photos, drink details, and precise location are not included in reminder analytics. You can turn reminders on or off in Notifications."),
        ("Content moderation", "Mugshot checks shared text against basic blocked terms. Shared photos, posts, comments, and profiles can be reported for human review. You can block abusive accounts. Private journal entries and private notes are excluded."),
        ("External processing", "Mugshot does not send content to OpenAI. Reports, review decisions, and appeals are handled by Mugshot."),
        ("Review and appeals", "Shared content may be held while screening or human review is pending. Automated checks can make mistakes. Mugshot reviewers decide flagged cases. Passing screening does not expand your selected audience or public-profile consent. You can view shared-content status, request reconsideration, and appeal enforcement decisions in the native app’s Safety and Account Status settings."),
        ("Your choices", "Settings includes audience defaults, public-profile sharing, push preferences, blocked accounts, appeals, data export, sign-out and account deletion."),
        ("Deletion and safety records", "Deleting your account removes your profile, journal, media, social access, and account access. Limited safety evidence and deletion receipts may remain in restricted records to prevent abuse and prove completion.")
    ]
}

private enum TermsDocument {
    static let sections = [
        ("Effective date", "This summary applies to the current Mugshot app release. The full, current terms are available from the link below."),
        ("Your content", "Only share photos, notes, and comments you have the right to use. Keep the coffee community respectful."),
        ("Safety review", "Shared content may be held for automated safety screening or human review. Mugshot may restrict content or accounts that violate community rules. Automated flags are not final enforcement decisions. Use Safety and Account Status to request reconsideration or appeal."),
        ("Your account", "You are responsible for keeping your account credentials private and for the audience you choose for each visit."),
        ("Questions", "Contact Mugshot support if you have questions about these terms or your account.")
    ]
}

#if DEBUG
private struct CafeDataNotices: View {
    @State private var entries: [CafeBranchIndex.Notice] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(entries, id: \.title) { notice in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(notice.title).font(.headline)
                        Text(verbatim: notice.body).font(.footnote).textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Color.espressoBrown)
            .padding(20)
        }
        .background(Color.creamWhite)
        .navigationTitle("Cafe data licenses")
        .navigationBarTitleDisplayMode(.inline)
        .task { entries = await CafeBranchIndex.shared.notices() }
    }
}
#endif
