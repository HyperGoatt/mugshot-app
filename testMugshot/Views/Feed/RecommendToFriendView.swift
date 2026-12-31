import SwiftUI
import Supabase

struct RecommendToFriendView: View {
    let accountID: UUID
    let visitID: UUID
    let title: String

    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var friends: [SocialConnection] = []
    @State private var selectedFriend: SocialConnection?
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    @State private var isLoading = true
    @State private var isSending = false
    @State private var loadError: String?
    @State private var sendError: String?
    @State private var sentTo: String?

    private var current: Bool { authModel.authenticatedUser?.id == accountID }
    private var tooLong: Bool { note.unicodeScalars.count > 280 }

    var body: some View {
        NavigationStack {
            if current {
                if let sentTo {
                    VStack(spacing: 14) {
                        Image(systemName: "paperplane.circle.fill")
                            .font(.largeTitle).foregroundStyle(Color.mugshotSageText)
                        Text("Sent to @\(sentTo)")
                            .font(.system(.title2, design: .serif))
                            .accessibilityIdentifier("postShare.confirmed")
                        Text("Find this post in Activity → Shared → Sent.")
                            .foregroundStyle(Color.roastBrown)
                        Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.espressoBrown)
                    .padding(24)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.creamWhite)
                } else {
                    sendForm
                }
            }
        }
        .onChange(of: current) { _, valid in if !valid { dismiss() } }
    }

    private var sendForm: some View {
        List {
            Section {
                MugshotSectionTitle(
                    title: title,
                    subtitle: "Your friend can find this in Activity → Shared. They need access to the original post."
                )
                .listRowBackground(Color.clear)
            }

            Section("Choose a friend") {
                if isLoading {
                    ProgressView("Loading friends…")
                } else if let loadError, friends.isEmpty {
                    VStack(alignment: .leading, spacing: DesignSystem.Space.xs) {
                        Text("Couldn’t load friends").font(.headline)
                        Text(loadError)
                        Text("Reopen this sheet to try again.")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else if friends.isEmpty {
                    Text("Add a friend to send a recommendation.")
                        .foregroundStyle(Color.roastBrown)
                } else {
                    ForEach(friends) { friend in
                        MugshotPersonChoice(
                            displayName: friend.displayName,
                            username: friend.username,
                            avatarURL: friend.avatarURL,
                            isSelected: selectedFriend?.userID == friend.userID
                        ) {
                            selectedFriend = friend
                        }
                        .disabled(isSending)
                    }
                }
            }

            Section("Optional note") {
                TextField("Why they might like it", text: $note, axis: .vertical)
                    .focused($noteFocused)
                    .lineLimit(2...4)
                    .frame(minHeight: 44)
                    .disabled(isSending)
                if tooLong {
                    Text("Keep your note to 280 characters.").font(.footnote).foregroundStyle(Color.roastBrown)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Color.creamWhite)
        .foregroundStyle(Color.espressoBrown)
        .tint(.mugshotSageText)
        .safeAreaInset(edge: .top, spacing: 0) {
            if isSending, let selectedFriend {
                VStack(alignment: .leading, spacing: DesignSystem.Space.xs) {
                    Text("Sending to @\(selectedFriend.username)")
                        .font(.subheadline.weight(.semibold))
                    Text("Closing won’t cancel this request.")
                        .font(.footnote)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DesignSystem.Space.md)
                .padding(.vertical, DesignSystem.Space.sm)
                .background(Color.sandBeige)
            } else if let sendError {
                MugshotFormError(
                    message: sendError,
                    identifier: "recommendation.error",
                    title: "Check delivery"
                )
            }
        }
        .navigationTitle("Share with a friend")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            MugshotToolbarAction(placement: .cancellationAction) {
                Button(isSending ? "Close" : "Cancel") { dismiss() }
            }
            MugshotToolbarAction(placement: .confirmationAction) {
                Button(isSending ? "Sending…" : "Send") {
                    guard let selectedFriend, !isSending else { return }
                    let submittedNote = note
                    noteFocused = false
                    sendError = nil
                    isSending = true
                    Task { await send(to: selectedFriend, note: submittedNote) }
                }
                .disabled(selectedFriend == nil || isSending || tooLong)
            }
        }
        .task { await loadFriends() }
    }

    @MainActor
    private func loadFriends() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            let rows = try await SocialDiscoveryService(
                client: try SupabaseClientProvider.shared.client()
            ).linkedOrderFriends(viewerID: accountID)
            guard !Task.isCancelled, current else { return }
            friends = rows
        } catch {
            loadError = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func send(to selectedFriend: SocialConnection, note: String) async {
        guard current else { return }
        do {
            try await ActivityService(client: SupabaseClientProvider.shared.client())
                .sendPost(visitID, from: accountID, to: selectedFriend.userID, note: note)
            guard current else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            sentTo = selectedFriend.username
        } catch {
            guard current else { return }
            isSending = false
            if let server = error as? PostgrestError, server.code == "42501" {
                sendError = "You can only send a post to a friend who can also see the original."
            } else if let interruption = error as? URLError,
               [.timedOut, .networkConnectionLost].contains(interruption.code) {
                sendError = "Delivery unconfirmed. Check Activity → Shared → Sent before sending again."
            } else {
                sendError = MugshotUserFacingError.message(for: error, context: .social)
            }
        }
    }
}
