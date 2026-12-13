import Contacts
import ContactsUI
import CoreImage.CIFilterBuiltins
import MessageUI
import SwiftUI

struct PeopleDiscoveryHubView: View {
    @ObservedObject var dataManager: DataManager
    var initialInviteSecret: String? = nil
    var source: PeopleDiscoverySource = .peopleHub
    private let isDesignPreview: Bool
    private let previewProfileURL: URL?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var query = ""
    @State private var capabilities = PeopleDiscoveryCapabilities.unavailable
    @State private var searchResults: [PeopleSearchResult] = []
    @State private var hasMoreSearchResults = false
    @State private var incoming: [SocialConnection] = []
    @State private var outgoing: [SocialConnection] = []
    @State private var friends: [SocialConnection] = []
    @State private var suggestions: [PeopleSuggestion] = []
    @State private var selectedProfile: PeopleProfileRoute?
    @State private var isLoading = false
    @State private var pendingIDs: Set<UUID> = []
    @State private var errorMessage: String?
    @State private var activeSheet: PeopleDiscoverySheet?
    @State private var selectedContact: SelectedContactInvitation?
    @State private var dismissedSuggestion: PeopleSuggestion?
    @State private var hasHandledInitialInvite = false

    init(
        dataManager: DataManager,
        initialInviteSecret: String? = nil,
        source: PeopleDiscoverySource = .peopleHub,
        previewPayload: PeopleHubPayload? = nil,
        previewProfileURL: URL? = nil
    ) {
        self.dataManager = dataManager
        self.initialInviteSecret = initialInviteSecret
        self.source = source
        self.isDesignPreview = previewPayload != nil
        self.previewProfileURL = previewProfileURL
        if let previewPayload {
            _capabilities = State(initialValue: PeopleDiscoveryCapabilities(
                contactMatching: false,
                invitations: true,
                suggestions: true,
                firstWeekPrompt: false
            ))
            _incoming = State(initialValue: previewPayload.requests)
            _outgoing = State(initialValue: previewPayload.sent)
            _friends = State(initialValue: previewPayload.friends)
            _suggestions = State(initialValue: previewPayload.suggestions)
#if DEBUG
            if MugshotLaunchEnvironment.isUITesting {
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("--people-state=pending"), let first = previewPayload.requests.first {
                    _pendingIDs = State(initialValue: [first.userID])
                }
                if arguments.contains("--people-state=unavailable") {
                    _errorMessage = State(initialValue: "People couldn’t load. Pull to refresh.")
                }
                if arguments.contains("--people-state=contact-error") {
                    _activeSheet = State(initialValue: .contactInvite)
                }
            }
#endif
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !incoming.isEmpty {
                        friendRequestSection
                    }

                    actionGrid

                    if isLoading && incoming.isEmpty && friends.isEmpty && suggestions.isEmpty {
                        ProgressView("Finding your coffee people…")
                            .frame(maxWidth: .infinity)
                    }

                    if let errorMessage {
                        MugshotStatusCard(
                            title: "Couldn’t update people",
                            message: errorMessage,
                            systemImage: "wifi.exclamationmark"
                        )
                    }

                    if let dismissedSuggestion {
                        let layout = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        layout {
                            Text("\(dismissedSuggestion.displayName) is hidden here.")
                                .font(.body)
                            if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                            Button {
                                Task { await undoDismiss(dismissedSuggestion) }
                            } label: {
                                Text("Undo")
                                    .font(.body.weight(.semibold))
                                    .fixedSize(horizontal: true, vertical: false)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .foregroundStyle(Color.mugshotSageText)
                        }
                        .padding(12)
                        .background(Color.mugshotMint.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                    }

                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        suggestionSection
                        connectionSection("Friends", rows: friends)
                        connectionSection("Sent", rows: outgoing)
                        if !isLoading && incoming.isEmpty && friends.isEmpty && suggestions.isEmpty {
                            discoveryEmptyState
                        }
                    } else {
                        searchSection
                    }
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .padding(16)
                .padding(.bottom, 32)
            }
            .background(Color.creamWhite)
            .navigationTitle("Find your people")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Name, @username, or profile link")
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                MugshotToolbarAction(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: authModel.authenticatedUser?.id) {
                if !isDesignPreview { await load() }
            }
            .task(id: query) { await search() }
            .task(id: initialInviteSecret) { await handleInitialInvite() }
            .refreshable { await load() }
            .navigationDestination(item: $selectedProfile) { route in
                PublicProfileView(route: route, dataManager: dataManager) {
                    await load()
                    await search(immediate: true)
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .contactsEducation:
                ContactDiscoveryEducationView {
                    activeSheet = .contactPicker
                }
                .modifier(MugshotDebugDynamicTypeModifier())
            case .contactPicker:
                SelectedContactPicker { contact in
                    selectedContact = contact
                    if contact != nil {
                        MugshotAnalytics.shared.capture(.peopleContactsSelectionCompleted(
                            selectedCount: 1,
                            usableCount: 1
                        ))
                    }
                    activeSheet = contact == nil ? nil : .contactInvite
                }
            case .contactInvite:
                ContactInviteComposerView(contact: selectedContact, service: isDesignPreview ? nil : try? peopleService())
                    .modifier(MugshotDebugDynamicTypeModifier())
            case .qr:
                ProfileQRCodeView(
                    displayName: authModel.profile?.displayName ?? "Mugshot friend",
                    username: authModel.profile?.username ?? "",
                    url: profileURL
                )
                .modifier(MugshotDebugDynamicTypeModifier())
            case .invite:
                FriendInviteShareView(service: isDesignPreview ? nil : try? peopleService())
                    .modifier(MugshotDebugDynamicTypeModifier())
            }
        }
        .onAppear {
            MugshotAnalytics.shared.capture(.peopleHubOpened(source: source))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { clearTransientContacts() }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, _ in
            clearTransientContacts()
        }
        .onDisappear { clearTransientContacts() }
    }

    private var profileURL: URL? {
        if let previewProfileURL { return previewProfileURL }
        guard let username = authModel.profile?.username else { return nil }
        return MugshotShareConfiguration.load().profileURL(username: username)
    }

    private var actionGrid: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if capabilities.invitations {
                discoveryAction(
                    "Invite contacts",
                    subtitle: "Private invite",
                    systemImage: "person.crop.circle.badge.plus"
                ) {
                    beginContactDiscovery()
                }
            }
            if let profileURL {
                ShareLink(item: profileURL, message: Text("Add me on Mugshot — @\(authModel.profile?.username ?? "")")) {
                    actionLabel("Share profile", subtitle: nil, systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded {
                    MugshotAnalytics.shared.capture(.peopleProfileShareOpened(format: "link", source: source))
                })
            } else {
                actionLabel("Share profile", subtitle: nil, systemImage: "square.and.arrow.up").opacity(0.55).accessibilityValue("Unavailable")
            }
            if profileURL != nil {
                discoveryAction("My QR", systemImage: "qrcode") {
                    MugshotAnalytics.shared.capture(.peopleProfileShareOpened(format: "qr", source: source))
                    activeSheet = .qr
                }
            } else {
                actionLabel("My QR", subtitle: nil, systemImage: "qrcode").opacity(0.55).accessibilityValue("Unavailable")
            }
        }
    }

    private func discoveryAction(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { actionLabel(title, subtitle: subtitle, systemImage: systemImage) }
            .buttonStyle(.plain)
    }

    private func actionLabel(_ title: String, subtitle: String?, systemImage: String) -> some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 6))
        return layout {
            Image(systemName: systemImage)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .multilineTextAlignment(textSize >= .xxLarge ? .leading : .center)
        .foregroundStyle(Color.mugshotSageText)
        .frame(maxWidth: .infinity, minHeight: textSize >= .xxLarge ? 52 : 82,
               alignment: textSize >= .xxLarge ? .leading : .center)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var suggestionSection: some View {
        if !suggestions.isEmpty {
            Divider()
            MugshotSectionTitle(title: "Suggested for you")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(suggestions) { suggestion in
                        PeopleSuggestionCard(
                            suggestion: suggestion,
                            isWorking: pendingIDs.contains(suggestion.id),
                            addAction: { Task { await sendRequest(to: suggestion.id, source: .suggestion) } },
                            openProfile: {
                                MugshotAnalytics.shared.capture(.peopleSuggestionOpened(
                                    reason: suggestion.reason,
                                    rankingVersion: suggestion.rankingVersion
                                ))
                                selectedProfile = PeopleProfileRoute(suggestion)
                            },
                            dismissAction: { Task { await dismissSuggestion(suggestion) } }
                        )
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 1, for: .scrollContent)
        }
    }

    private var friendRequestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MugshotSectionTitle(
                title: "Friend requests",
                subtitle: "Accept to become friends on Mugshot."
            )
            ForEach(incoming) { person in
                PeopleDiscoveryRow(
                    displayName: person.displayName,
                    username: person.username,
                    avatarURL: person.avatarURL,
                    subtitle: nil,
                    state: .incoming,
                    isWorking: pendingIDs.contains(person.userID),
                    primaryAction: { Task { await respond(person, accept: true) } },
                    secondaryAction: { Task { await respond(person, accept: false) } },
                    openProfile: { selectedProfile = PeopleProfileRoute(person) }
                )
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        if searchResults.isEmpty && !isLoading {
            if capabilities.invitations {
                MugsyEmptyStateView(
                    placement: .friendsEmpty,
                    title: errorMessage == nil ? "No match yet" : "Try another search",
                    message: "Try their name or @username, or send a private invitation.",
                    primaryAction: MugsyEmptyStateAction("Invite a contact", systemImage: "person.crop.circle.badge.plus", accessibilityHint: "Opens a private contact invitation") {
                        beginContactDiscovery()
                    },
                    secondaryAction: MugsyEmptyStateAction("Create invite link", systemImage: "square.and.arrow.up", accessibilityHint: "Creates a private friend invitation") {
                        activeSheet = .invite
                    }
                )
            } else {
                ContentUnavailableView(errorMessage == nil ? "No match yet" : "Search unavailable", systemImage: "person.slash", description: Text("Try their exact @username later."))
            }
        } else {
            MugshotSectionTitle(title: "People")
            ForEach(searchResults) { person in
                PeopleDiscoveryRow(
                    displayName: person.displayName,
                    username: person.username,
                    avatarURL: person.avatarURL,
                    subtitle: person.mutualFriendCount > 0
                        ? "\(person.mutualFriendCount) mutual friend\(person.mutualFriendCount == 1 ? "" : "s")"
                        : person.location,
                    state: person.friendshipState,
                    isWorking: pendingIDs.contains(person.id),
                    primaryAction: { Task { await sendRequest(to: person.id, source: .search) } },
                    openProfile: { selectedProfile = PeopleProfileRoute(person) }
                )
            }
            if hasMoreSearchResults {
                Button {
                    Task { await loadMoreSearchResults() }
                } label: {
                    if isLoading { ProgressView() } else { Text("Load more people") }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                .disabled(isLoading)
            }
        }
    }

    @ViewBuilder
    private func connectionSection(_ title: String, rows: [SocialConnection]) -> some View {
        if !rows.isEmpty {
            Divider()
            MugshotSectionTitle(title: title)
            ForEach(rows) { person in
                PeopleDiscoveryRow(
                    displayName: person.displayName,
                    username: person.username,
                    avatarURL: person.avatarURL,
                    subtitle: nil,
                    state: relationshipState(person.kind),
                    isWorking: pendingIDs.contains(person.userID),
                    primaryAction: {
                        Task {
                            if person.kind == "incoming" {
                                await respond(person, accept: true)
                            } else {
                                selectedProfile = PeopleProfileRoute(person)
                            }
                        }
                    },
                    secondaryAction: person.kind == "incoming" ? {
                        Task { await respond(person, accept: false) }
                    } : nil,
                    openProfile: { selectedProfile = PeopleProfileRoute(person) }
                )
            }
        }
    }

    @ViewBuilder
    private var discoveryEmptyState: some View {
        if capabilities.invitations {
            MugsyEmptyStateView(
                placement: .friendsEmpty,
                title: errorMessage == nil ? "Your coffee people are out there" : "Invite someone you know",
                message: "Choose a contact or create a private invitation link.",
                primaryAction: MugsyEmptyStateAction("Invite a contact", systemImage: "person.crop.circle.badge.plus", accessibilityHint: "Opens a private contact invitation") {
                    beginContactDiscovery()
                },
                secondaryAction: MugsyEmptyStateAction("Create invite link", systemImage: "square.and.arrow.up", accessibilityHint: "Creates a private friend invitation") {
                    activeSheet = .invite
                }
            )
        } else {
            ContentUnavailableView(
                "Find friends by username",
                systemImage: "person.2",
                description: Text("Search for an exact @username. More discovery options are temporarily unavailable.")
            )
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let discovery = try peopleService()
            capabilities = try await discovery.capabilities()
            let hub = try await discovery.hub()
            incoming = hub.requests
            outgoing = hub.sent
            friends = hub.friends
            suggestions = hub.suggestions
            errorMessage = hub.partialErrors.isEmpty
                ? nil
                : "Some people sections couldn’t update. Pull to refresh and try again."
        } catch is CancellationError {
        } catch {
            capabilities = .unavailable
            do {
                let social = try SocialDiscoveryService(client: SupabaseClientProvider.shared.client())
                async let incomingRows = social.connections(kind: "incoming")
                async let outgoingRows = social.connections(kind: "outgoing")
                async let friendRows = social.connections(kind: "friends")
                (incoming, outgoing, friends) = try await (
                    incomingRows, outgoingRows, friendRows
                )
                suggestions = []
                errorMessage = nil
            } catch {
                errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
            }
        }
    }

    @MainActor
    private func search(immediate: Bool = false) async {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            searchResults = []
            hasMoreSearchResults = false
            return
        }
        if !immediate { try? await Task.sleep(for: .milliseconds(250)) }
        guard !Task.isCancelled else { return }
        if let url = URL(string: value),
           let route = MugshotProfileSharedLinkRoute.resolve(url),
           route.slug.hasPrefix("@") {
            query = String(route.slug.dropFirst())
        }
        let started = Date()
        isLoading = true
        defer { isLoading = false }
        do {
            searchResults = try await peopleService().search(query: query)
            hasMoreSearchResults = searchResults.count == 20
            errorMessage = nil
            MugshotAnalytics.shared.capture(.peopleSearchCompleted(
                resultCount: searchResults.count,
                outcome: "success",
                durationSeconds: Int(Date().timeIntervalSince(started))
            ))
        } catch is CancellationError {
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
            MugshotAnalytics.shared.capture(.peopleSearchCompleted(
                resultCount: 0, outcome: "failed", durationSeconds: Int(Date().timeIntervalSince(started))
            ))
        }
    }

    @MainActor
    private func loadMoreSearchResults() async {
        guard !isLoading, let cursor = searchResults.last else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let next = try await peopleService().search(query: query, after: cursor)
            let knownIDs = Set(searchResults.map(\.id))
            searchResults.append(contentsOf: next.filter { !knownIDs.contains($0.id) })
            hasMoreSearchResults = next.count == 20
            errorMessage = nil
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func sendRequest(to userID: UUID, source: PeopleDiscoverySource) async {
        guard !pendingIDs.contains(userID) else { return }
        pendingIDs.insert(userID)
        defer { pendingIDs.remove(userID) }
        do {
            try await peopleService().sendFriendRequest(to: userID, source: source)
            updateState(userID: userID, state: .outgoing)
            errorMessage = nil
            MugshotAnalytics.shared.capture(.peopleFriendRequestCompleted(
                action: "send", outcome: "success", source: source
            ))
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
            MugshotAnalytics.shared.capture(.peopleFriendRequestCompleted(
                action: "send", outcome: "failed", source: source
            ))
        }
    }

    @MainActor
    private func respond(_ connection: SocialConnection, accept: Bool) async {
        pendingIDs.insert(connection.userID)
        defer { pendingIDs.remove(connection.userID) }
        do {
            try await SocialDiscoveryService(client: SupabaseClientProvider.shared.client())
                .respond(to: connection.relationshipID, accept: accept)
            await load()
            MugshotAnalytics.shared.capture(.peopleFriendRequestCompleted(
                action: accept ? "accept" : "decline", outcome: "success", source: .peopleHub
            ))
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func dismissSuggestion(_ suggestion: PeopleSuggestion) async {
        suggestions.removeAll { $0.id == suggestion.id }
        dismissedSuggestion = suggestion
        do {
            try await peopleService().dismissSuggestion(userID: suggestion.id)
            MugshotAnalytics.shared.capture(.peopleSuggestionDismissed(
                reason: suggestion.reason, action: "dismiss", rankingVersion: suggestion.rankingVersion
            ))
        } catch {
            suggestions.append(suggestion)
            dismissedSuggestion = nil
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func undoDismiss(_ suggestion: PeopleSuggestion) async {
        do {
            try await peopleService().dismissSuggestion(userID: suggestion.id, undo: true)
            suggestions.insert(suggestion, at: 0)
            dismissedSuggestion = nil
            MugshotAnalytics.shared.capture(.peopleSuggestionDismissed(
                reason: suggestion.reason, action: "undo", rankingVersion: suggestion.rankingVersion
            ))
        } catch { errorMessage = MugshotUserFacingError.message(for: error, context: .social) }
    }

    @MainActor
    private func handleInitialInvite() async {
        guard !hasHandledInitialInvite, let initialInviteSecret else { return }
        hasHandledInitialInvite = true
        await resolveInvite(initialInviteSecret, source: .inviteLink)
    }

    @MainActor
    private func resolveInvite(_ secret: String, source: PeopleDiscoverySource) async {
        isLoading = true
        defer { isLoading = false }
        do {
            guard let resolved = try await peopleService().resolveInvite(secret: secret) else {
                errorMessage = "This invitation is unavailable. Ask your friend for a new link, or find them by @username."
                MugshotAnalytics.shared.capture(.peopleInviteResolved(outcome: "failed", source: source))
                return
            }
            selectedProfile = PeopleProfileRoute(
                id: resolved.userID,
                displayName: resolved.displayName,
                username: resolved.username,
                state: resolved.friendshipState
            )
            MugshotAnalytics.shared.capture(.peopleInviteResolved(outcome: "success", source: source))
        } catch {
            errorMessage = "Mugshot couldn’t open that invitation. Please try again."
            MugshotAnalytics.shared.capture(.peopleInviteResolved(outcome: "failed", source: source))
        }
    }

    private func updateState(userID: UUID, state: FriendshipState) {
        searchResults = searchResults.map { person in
            guard person.id == userID else { return person }
            return PeopleSearchResult(
                id: person.id, displayName: person.displayName, username: person.username,
                bio: person.bio, location: person.location, favoriteDrink: person.favoriteDrink,
                avatarURL: person.avatarURL, bannerURL: person.bannerURL,
                friendshipState: state, mutualFriendCount: person.mutualFriendCount,
                rankBucket: person.rankBucket, matchScore: person.matchScore
            )
        }
        suggestions.removeAll { $0.id == userID }
    }

    private func peopleService() throws -> PeopleDiscoveryService {
        PeopleDiscoveryService(client: try SupabaseClientProvider.shared.client())
    }

    private func beginContactDiscovery() {
        MugshotAnalytics.shared.capture(.peopleContactsStarted(mode: "invite"))
        activeSheet = .contactsEducation
    }

    private func clearTransientContacts() {
        selectedContact = nil
        if activeSheet == .contactInvite || activeSheet == .contactPicker {
            activeSheet = nil
        }
    }

    private func relationshipState(_ kind: String) -> FriendshipState {
        switch kind {
        case "incoming": .incoming
        case "outgoing": .outgoing
        case "friends": .friends
        case "blocked": .blocked
        default: .none
        }
    }
}

private enum PeopleDiscoverySheet: String, Identifiable {
    case contactsEducation, contactPicker, contactInvite, qr, invite
    var id: String { rawValue }
}

private struct PeopleDiscoveryRow: View {
    let displayName: String
    let username: String
    let avatarURL: String?
    let subtitle: String?
    let state: FriendshipState
    let isWorking: Bool
    let primaryAction: () -> Void
    var secondaryAction: (() -> Void)? = nil
    let openProfile: () -> Void
    var dismissAction: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let stacked = textSize.isAccessibilitySize || secondaryAction != nil
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: openProfile) {
                HStack(spacing: 12) {
                    if !textSize.isAccessibilitySize {
                        MugshotAvatar(name: displayName, size: 48, imageURL: avatarURL)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                        MugshotHandleText(username: username)
                            .font(.subheadline)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.footnote)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.roastBrown)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens profile")

            let actions = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            actions {
                if state == .none || state == .incoming {
                    Button(action: primaryAction) {
                        HStack(spacing: 6) {
                            if isWorking { ProgressView().controlSize(.small) }
                            Text(state == .incoming ? "Accept" : "Add")
                        }
                        .frame(maxWidth: stacked ? .infinity : nil)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isWorking)
                    .accessibilityHint(state == .incoming ? "Accepts \(displayName)’s request" : "Sends a friend request to \(displayName)")
                } else {
                    Text(state == .friends ? "Friends" : state == .outgoing ? "Sent" : "View")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                }
                if let secondaryAction {
                    Button(role: .destructive, action: secondaryAction) {
                        Text("Decline")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityHint("Declines \(displayName)’s request")
                }
                if let dismissAction {
                    Button(action: dismissAction) {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.roastBrown)
                    .accessibilityLabel("Hide suggestion for \(displayName)")
                }
            }
        }
    }
}

private struct PeopleSuggestionCard: View {
    let suggestion: PeopleSuggestion
    let isWorking: Bool
    let addAction: () -> Void
    let openProfile: () -> Void
    let dismissAction: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                Button(action: openProfile) {
                    HStack(spacing: 10) {
                        if !textSize.isAccessibilitySize {
                            MugshotAvatar(name: suggestion.displayName, size: 46, imageURL: suggestion.avatarURL)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(suggestion.displayName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.espressoBrown)
                            MugshotHandleText(username: suggestion.username)
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens profile")

                Button(action: dismissAction) {
                    Group {
                        if textSize.isAccessibilitySize {
                            Text("Hide")
                                .font(.subheadline.weight(.semibold))
                        } else {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.roastBrown)
                .accessibilityLabel("Hide suggestion for \(suggestion.displayName)")
            }

            Label(suggestion.reasonText, systemImage: suggestion.reasonSystemImage)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: addAction) {
                HStack {
                    if isWorking { ProgressView().controlSize(.small) }
                    Text("Add")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(isWorking)
            .accessibilityHint("Sends a friend request to \(suggestion.displayName)")
        }
        .padding(14)
        .containerRelativeFrame(.horizontal) { length, _ in
            min(textSize.isAccessibilitySize ? 480 : 286, max(0, length - 22))
        }
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.card))
    }
}

private struct ContactDiscoveryEducationView: View {
    @Environment(\.dismiss) private var dismiss
    let continueAction: () -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "message")
                        .font(.largeTitle)
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityHidden(true)
                    Text("Invite one contact")
                        .mugshotDisplay(size: 30)
                        .accessibilityAddTraits(.isHeader)
                    Text("Choose one person. Mugshot prepares a private invitation in Messages. Their phone number stays on this device. Mugshot never uploads it.")
                    Label("Nothing is sent until you tap Send in Messages.", systemImage: "lock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.roastBrown)
                    Button {
                        dismiss()
                        DispatchQueue.main.async { continueAction() }
                    } label: {
                        Text("Choose a contact").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button(role: .cancel) { dismiss() } label: {
                        Text("Not now").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: 480)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.creamWhite)
            .navigationTitle("Contacts")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct SelectedContactPicker: UIViewControllerRepresentable {
    let completion: (SelectedContactInvitation?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let controller = CNContactPickerViewController()
        controller.delegate = context.coordinator
        controller.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        controller.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return controller
    }
    func updateUIViewController(_ uiViewController: CNContactPickerViewController, context: Context) {}

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let completion: (SelectedContactInvitation?) -> Void
        init(completion: @escaping (SelectedContactInvitation?) -> Void) { self.completion = completion }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            guard let phoneNumber = contact.phoneNumbers.first?.value.stringValue else {
                completion(nil)
                return
            }
            completion(SelectedContactInvitation(
                id: "contact_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))",
                displayName: CNContactFormatter.string(from: contact, style: .fullName) ?? "Selected contact",
                phoneNumber: phoneNumber
            ))
        }
        func contactPickerDidCancel(_ picker: CNContactPickerViewController) { completion(nil) }
    }
}

private struct ContactInviteComposerView: View {
    let contact: SelectedContactInvitation?
    let service: PeopleDiscoveryService?
    @Environment(\.dismiss) private var dismiss
    @State private var inviteURL: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isShowingMessage = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "message.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(Color.mugshotSageText)
                    Text("Invite \(contact?.displayName ?? "your friend")")
                        .mugshotDisplay(size: 27)
                        .multilineTextAlignment(.center)
                    Text("The phone number stays on this device. Mugshot creates the invitation link. You decide when to tap Send in Messages.")
                        .font(.body)
                        .foregroundStyle(Color.secondaryText)
                        .multilineTextAlignment(.center)
                    if isLoading {
                        ProgressView("Creating invitation…")
                    } else if inviteURL != nil, MFMessageComposeViewController.canSendText() {
                        Button("Open Messages") { isShowingMessage = true }
                            .buttonStyle(PrimaryButtonStyle())
                    } else {
                        MugshotStatusCard(
                            title: "Invitation unavailable",
                            message: errorMessage ?? "Messages is not available on this device.",
                            systemImage: "message.badge.filled.fill"
                        )
                        if errorMessage != nil {
                            Button("Retry") { Task { await load() } }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .background(Color.creamWhite)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("Private invitation")
            .toolbar { MugshotToolbarAction(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { await load() }
            .sheet(isPresented: $isShowingMessage) {
                if let contact, let inviteURL {
                    PeopleMessageComposeView(
                        recipient: contact.phoneNumber,
                        body: "Join me on Mugshot so we can share our coffee finds: \(inviteURL.absoluteString)"
                    ) { outcome in
                        MugshotAnalytics.shared.capture(.peopleInviteHandoffCompleted(outcome: outcome))
                        isShowingMessage = false
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            guard let service else { throw PeopleDiscoveryError.invalidResponse }
            let invite = try await service.createInvite()
            guard let url = service.inviteURL(invite) else { throw PeopleDiscoveryError.invalidResponse }
            inviteURL = url
            isLoading = false
            MugshotAnalytics.shared.capture(.peopleInviteCreated(outcome: "success"))
        } catch {
            isLoading = false
            errorMessage = "Mugshot couldn’t create an invitation yet."
            MugshotAnalytics.shared.capture(.peopleInviteCreated(outcome: "failed"))
        }
    }
}

private struct PeopleMessageComposeView: UIViewControllerRepresentable {
    let recipient: String
    let body: String
    let completion: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.recipients = [recipient]
        controller.body = body
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let completion: (String) -> Void
        init(completion: @escaping (String) -> Void) { self.completion = completion }

        func messageComposeViewController(
            _ controller: MFMessageComposeViewController,
            didFinishWith result: MessageComposeResult
        ) {
            let outcome: String
            switch result {
            case .sent: outcome = "completed"
            case .cancelled: outcome = "canceled"
            case .failed: outcome = "failed"
            @unknown default: outcome = "failed"
            }
            controller.dismiss(animated: true) { self.completion(outcome) }
        }
    }
}

private struct ProfileQRCodeView: View {
    let displayName: String
    let username: String
    let url: URL?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text(displayName).mugshotDisplay(size: 26)
                    if !username.isEmpty { MugshotHandleText(username: username).foregroundStyle(Color.mugshotSageText) }
                    if let url, let image = QRCodeRenderer.image(for: url.absoluteString) {
                        Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 280).accessibilityLabel("QR code for \(url.absoluteString)")
                        Text(url.absoluteString).font(.footnote).textSelection(.enabled)
                        ShareLink(item: url, message: Text("Add me on Mugshot — @\(username)")) {
                            Label("Share profile", systemImage: "square.and.arrow.up")
                        }.buttonStyle(PrimaryButtonStyle())
                    } else {
                        MugshotStatusCard(title: "Profile link unavailable", message: "Complete your username and try again.", systemImage: "person.crop.circle.badge.exclamationmark")
                    }
                }
                .padding(24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .background(Color.creamWhite)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("My QR")
            .toolbar { MugshotToolbarAction(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

private enum QRCodeRenderer {
    static func image(for value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

private struct FriendInviteShareView: View {
    let service: PeopleDiscoveryService?
    @Environment(\.dismiss) private var dismiss
    @State private var invite: FriendInvite?
    @State private var url: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var shareItems: [Any]?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if isLoading { ProgressView("Creating invitation…") }
                    else if let invite, let url {
                        Image(systemName: "cup.and.saucer.fill").font(.system(size: 44)).foregroundStyle(Color.mugshotSageText)
                        Text("Invite a coffee friend").mugshotDisplay(size: 27)
                        Text("They can reopen this private link after installing Mugshot.")
                            .multilineTextAlignment(.center).foregroundStyle(Color.secondaryText)
                        Text(invite.code).font(.title2.monospaced().weight(.semibold)).textSelection(.enabled)
                        Button {
                            shareItems = ["Join me on Mugshot so we can share our coffee finds:", url]
                        } label: {
                            Label("Choose someone to invite", systemImage: "square.and.arrow.up")
                        }.buttonStyle(PrimaryButtonStyle())
                    } else {
                        MugshotStatusCard(title: "Invitation unavailable", message: errorMessage ?? "Please try again.", systemImage: "wifi.exclamationmark")
                        Button("Retry") { Task { await load() } }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(24)
                .frame(maxWidth: 500)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            .background(Color.creamWhite)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("Invite")
            .toolbar { MugshotToolbarAction(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { await load() }
            .sheet(isPresented: Binding(
                get: { shareItems != nil },
                set: { if !$0 { shareItems = nil } }
            )) {
                if let shareItems {
                    PeopleInviteActivityShareView(items: shareItems) { outcome in
                        MugshotAnalytics.shared.capture(.peopleInviteHandoffCompleted(outcome: outcome))
                        self.shareItems = nil
                    }
                }
            }
        }
    }
    @MainActor private func load() async {
        isLoading = true; errorMessage = nil
        do {
            guard let service else { throw PeopleDiscoveryError.invalidResponse }
            let created = try await service.createInvite()
            invite = created; url = service.inviteURL(created); isLoading = false
            MugshotAnalytics.shared.capture(.peopleInviteCreated(outcome: url == nil ? "failed" : "success"))
        } catch {
            isLoading = false; errorMessage = "Mugshot couldn’t create an invitation yet."
            MugshotAnalytics.shared.capture(.peopleInviteCreated(outcome: "failed"))
        }
    }
}

private struct PeopleInviteActivityShareView: UIViewControllerRepresentable {
    let items: [Any]
    let completion: (String) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            DispatchQueue.main.async {
                completion(error == nil ? (completed ? "completed" : "canceled") : "failed")
            }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

extension PeopleProfileRoute {
    init(_ suggestion: PeopleSuggestion) {
        self.init(id: suggestion.id, displayName: suggestion.displayName,
                  username: suggestion.username, state: suggestion.friendshipState)
    }
}

#if DEBUG
struct PeopleDiscoveryHubPreviewHost: View {
    @ObservedObject var dataManager: DataManager

    private let payload = PeopleHubPayload(
        requests: [
            SocialConnection(
                relationshipID: UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!,
                userID: UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!,
                displayName: "Maya Chen",
                username: "mayach",
                avatarURL: nil,
                createdAt: "2026-09-17T12:00:00Z",
                kind: "incoming"
            )
        ],
        sent: [],
        friends: [
            SocialConnection(
                relationshipID: UUID(uuidString: "A2000000-0000-4000-8000-000000000001")!,
                userID: UUID(uuidString: "A2000000-0000-4000-8000-000000000002")!,
                displayName: "Grace",
                username: "lghammond0",
                avatarURL: nil,
                createdAt: "2026-09-10T12:00:00Z",
                kind: "friends"
            ),
            SocialConnection(
                relationshipID: UUID(uuidString: "A2000000-0000-4000-8000-000000000003")!,
                userID: UUID(uuidString: "A2000000-0000-4000-8000-000000000004")!,
                displayName: "Papa",
                username: "jrosso4",
                avatarURL: nil,
                createdAt: "2026-09-09T12:00:00Z",
                kind: "friends"
            )
        ],
        suggestions: [
            PeopleSuggestion(
                id: UUID(uuidString: "A3000000-0000-4000-8000-000000000001")!,
                displayName: "Elena Park",
                username: "elenapours",
                avatarURL: nil,
                friendshipState: .none,
                mutualFriendCount: 3,
                reason: "mutual_friends",
                rankingVersion: "people_v2"
            ),
            PeopleSuggestion(
                id: UUID(uuidString: "A3000000-0000-4000-8000-000000000002")!,
                displayName: "Jon Bell",
                username: "jonbrews",
                avatarURL: nil,
                friendshipState: .none,
                mutualFriendCount: 0,
                reason: "interacted_with_you",
                rankingVersion: "people_v2"
            ),
            PeopleSuggestion(
                id: UUID(uuidString: "A3000000-0000-4000-8000-000000000003")!,
                displayName: "Nia Cole",
                username: "niacoffee",
                avatarURL: nil,
                friendshipState: .none,
                mutualFriendCount: 0,
                reason: "shared_list",
                rankingVersion: "people_v2"
            )
        ],
        partialErrors: [:]
    )

    var body: some View {
        PeopleDiscoveryHubView(
            dataManager: dataManager,
            previewPayload: ProcessInfo.processInfo.arguments.contains("--people-state=unavailable")
                ? PeopleHubPayload(requests: [], sent: [], friends: [], suggestions: [], partialErrors: [:])
                : payload,
            previewProfileURL: URL(string: "https://mugshot.app/@joer")
        )
    }
}
#endif
