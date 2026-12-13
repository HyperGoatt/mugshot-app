import SwiftUI

struct BlockedUsersSettingsView: View {
    @ObservedObject var dataManager: DataManager
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var blockedUsers: [SocialConnection] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var pendingUnblock: SocialConnection?
    @State private var unblockingUserID: UUID?
    @State private var loadedAccountID: UUID?

    var body: some View {
        Form {
            if let statusMessage {
                Section {
                    Label(statusMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityElement(children: .combine)
                }
            }

            if let errorMessage, !blockedUsers.isEmpty {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityElement(children: .combine)
                }
            }

            Section {
                if authModel.authenticatedUser == nil {
                    ContentUnavailableView(
                        "Sign in required",
                        systemImage: "person.badge.key.fill",
                        description: Text("Sign in to view and manage blocked accounts.")
                    )
                } else if isLoading && blockedUsers.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Loading blocked accounts…")
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityElement(children: .combine)
                } else if let errorMessage, blockedUsers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Couldn’t load blocked accounts", systemImage: "wifi.exclamationmark")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.secondaryText)
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(.vertical, 8)
                } else if blockedUsers.isEmpty {
                    ContentUnavailableView(
                        "No blocked accounts",
                        systemImage: "hand.raised.slash",
                        description: Text("Accounts you block will appear here.")
                    )
                } else {
                    ForEach(blockedUsers) { person in
                        ViewThatFits(in: .horizontal) {
                            if !textSize.isAccessibilitySize {
                                HStack(spacing: DesignSystem.Space.sm) {
                                    identity(person).fixedSize()
                                    Spacer(minLength: 0)
                                    unblockButton(person).fixedSize()
                                }
                            }
                            VStack(alignment: .leading, spacing: DesignSystem.Space.sm) {
                                identity(person)
                                unblockButton(person)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("Blocked accounts")
            } footer: {
                Text("Blocked people cannot find your profile or interact with your shared Mugshots. Each person’s private journal remains unchanged.")
            }
        }
        .tint(.mugshotSageText)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .navigationTitle("Blocked Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: authModel.authenticatedUser?.id) { await load() }
        .onChange(of: authModel.authenticatedUser?.id) { _, accountID in
            guard loadedAccountID != accountID else { return }
            blockedUsers = []
            pendingUnblock = nil
            unblockingUserID = nil
            statusMessage = nil
            errorMessage = nil
            isLoading = accountID != nil
            loadedAccountID = accountID
        }
        .refreshable { await load() }
        .alert(
            "Unblock @\(pendingUnblock?.username ?? "this account")?",
            isPresented: Binding(
                get: { pendingUnblock != nil },
                set: { if !$0 { pendingUnblock = nil } }
            ),
            presenting: pendingUnblock
        ) { person in
            Button("Unblock") { Task { await unblock(person) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(SocialSafetyCopy.unblockConsequences)
        }
    }

    private func identity(_ person: SocialConnection) -> some View {
        HStack(spacing: DesignSystem.Space.sm) {
            if !textSize.isAccessibilitySize {
                MugshotAvatar(name: person.displayName, size: 44, imageURL: person.avatarURL)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(person.displayName)
                    .font(.headline)
                    .foregroundStyle(Color.espressoBrown)
                Text("@\(person.username)")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func unblockButton(_ person: SocialConnection) -> some View {
        let pending = unblockingUserID == person.userID
        return Button {
            pendingUnblock = person
        } label: {
            Text("Unblock")
                .opacity(pending ? 0 : 1)
                .overlay {
                    if pending { ProgressView().tint(Color.mugshotSageText) }
                }
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(unblockingUserID != nil)
        .accessibilityLabel("Unblock @\(person.username)")
        .accessibilityValue(pending ? "Unblocking…" : "")
    }

    @MainActor
    private func load() async {
        guard let expectedAccountID = authModel.authenticatedUser?.id else {
            blockedUsers = []
            errorMessage = nil
            loadedAccountID = nil
            return
        }
        if loadedAccountID != expectedAccountID {
            blockedUsers = []
            pendingUnblock = nil
            unblockingUserID = nil
            statusMessage = nil
            errorMessage = nil
            loadedAccountID = expectedAccountID
        }
        isLoading = true
        defer {
            if authModel.authenticatedUser?.id == expectedAccountID {
                isLoading = false
            }
        }
        do {
            let client = try SupabaseClientProvider.shared.client()
            guard client.auth.currentUser?.id == expectedAccountID else { return }
            let loaded = try await SocialSafetyService(client: client).blockedUsers(
                accountID: expectedAccountID
            )
            guard authModel.authenticatedUser?.id == expectedAccountID,
                  client.auth.currentUser?.id == expectedAccountID else { return }
            blockedUsers = loaded
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            guard authModel.authenticatedUser?.id == expectedAccountID else { return }
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func unblock(_ person: SocialConnection) async {
        guard let expectedAccountID = authModel.authenticatedUser?.id,
              loadedAccountID == expectedAccountID,
              blockedUsers.contains(where: { $0.userID == person.userID }),
              unblockingUserID == nil else { return }
        unblockingUserID = person.userID
        defer {
            if authModel.authenticatedUser?.id == expectedAccountID {
                unblockingUserID = nil
            }
        }
        errorMessage = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            guard client.auth.currentUser?.id == expectedAccountID else { return }
            try await SocialSafetyService(client: client).unblock(
                userID: person.userID,
                expectedAccountID: expectedAccountID
            )
            guard authModel.authenticatedUser?.id == expectedAccountID,
                  client.auth.currentUser?.id == expectedAccountID else { return }
            blockedUsers.removeAll { $0.userID == person.userID }
            statusMessage = "@\(person.username) is unblocked."
            dataManager.noteJournalMutation()
        } catch {
            guard authModel.authenticatedUser?.id == expectedAccountID else { return }
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }
}
