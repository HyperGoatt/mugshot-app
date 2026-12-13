import SwiftUI

struct RecommendToFriendView: View {
    let kind: TrustedRecommendationKind
    let targetID: UUID
    let title: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends: [SocialConnection] = []
    @State private var selectedFriend: SocialConnection?
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    @State private var isLoading = true
    @State private var isSending = false
    @State private var loadError: String?
    @State private var sendError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    MugshotSectionTitle(
                        title: title,
                        subtitle: "Only the friend you choose receives this recommendation and your note."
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
                    .disabled(selectedFriend == nil || isSending)
                }
            }
            .task { await loadFriends() }
        }
    }

    @MainActor
    private func loadFriends() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            friends = try await SocialDiscoveryService(
                client: try SupabaseClientProvider.shared.client()
            ).connections(kind: "friends")
        } catch {
            loadError = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func send(to selectedFriend: SocialConnection, note: String) async {
        do {
            _ = try await SocialDiscoveryService(
                client: try SupabaseClientProvider.shared.client()
            ).recommend(
                to: selectedFriend.userID,
                kind: kind,
                targetID: targetID,
                note: note
            )
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            isSending = false
            if let interruption = error as? URLError,
               [.timedOut, .networkConnectionLost].contains(interruption.code) {
                sendError = "Delivery unconfirmed. Check with @\(selectedFriend.username) before sending again."
            } else {
                sendError = MugshotUserFacingError.message(for: error, context: .social)
            }
        }
    }
}
