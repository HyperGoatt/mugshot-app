import MapKit
import SwiftUI

/// Keeps action labels intact when the sheet, type size or language changes.
struct CafeListActions<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content() }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }
}

struct SharedCafeListsView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ObservedObject var dataManager: DataManager
    let currentUserID: UUID

    @State private var lists: [CollaborativeCafeList] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var activeSheet: RootSheet?
    @State private var invitationActionID: UUID?
    @State private var stateAccountID: UUID?
    @State private var activeLoadRequestID: UUID?

    private var invitations: [CollaborativeCafeList] {
        accountScopedLists.filter { $0.accessKind == .pendingInvitation }
    }

    private var availableLists: [CollaborativeCafeList] {
        accountScopedLists.filter { $0.accessKind != .pendingInvitation }
    }

    private var accountScopedLists: [CollaborativeCafeList] {
        stateAccountID == currentUserID ? lists : []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let header = textSize >= .xLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            header {
                MugshotSectionTitle(
                    title: "Cafe lists",
                    subtitle: "Save a route, plan a trip, or build one together."
                )
                Button {
                    activeSheet = .create(accountID: currentUserID)
                } label: {
                    Label("New list", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityHint("Creates a private or shared cafe list")
            }

            if DiscoveryFeatureFlags.isEnabled(.publicLists) {
                PublicCafeListsSection(
                    dataManager: dataManager,
                    currentUserID: currentUserID
                )
            }

            if stateAccountID != currentUserID || (isLoading && !hasLoaded) {
                MugshotLoadingState(layout: .collection, count: 3, label: "Loading cafe lists")
            } else if let errorMessage, !hasLoaded {
                MugshotRecoveryCard(
                    title: "Cafe lists need another try",
                    message: errorMessage,
                    actionTitle: "Try again"
                ) {
                    Task { await load(for: currentUserID) }
                }
            } else {
                if !invitations.isEmpty {
                    invitationSection
                }

                if availableLists.isEmpty {
                    emptyState
                } else {
                    listCarousel
                }

                if let errorMessage {
                    InlineCafeListNotice(
                        title: "Couldn’t refresh cafe lists",
                        message: errorMessage,
                        actionTitle: "Try again"
                    ) {
                        Task { await load(for: currentUserID) }
                    }
                }
            }
        }
        .onChange(of: currentUserID) { _, accountID in
            resetStateIfNeeded(for: accountID)
        }
        .task(id: currentUserID) { await load(for: currentUserID) }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case let .create(accountID):
                CafeListEditorSheet(mode: .create, accountID: accountID) { created, _ in
                    guard accountID == currentUserID,
                          accountID == stateAccountID else { return }
                    activeSheet = nil
                    lists.removeAll { $0.id == created.id }
                    lists.insert(created, at: 0)
                }
            }
        }
    }

    private var invitationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MugshotSectionTitle(
                title: "Invitations",
                subtitle: "You choose whether to join each shared list."
            )

            ForEach(invitations) { list in
                CafeListInvitationCard(
                    list: list,
                    actionsDisabled: invitationActionID != nil,
                    showsProgress: invitationActionID == list.id,
                    onDecline: { Task { await respond(to: list, accept: false) } },
                    onAccept: { Task { await respond(to: list, accept: true) } }
                )
            }
        }
    }

    private var listCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(availableLists) { list in
                    NavigationLink {
                        CollaborativeCafeListDetailView(
                            initialList: list,
                            dataManager: dataManager,
                            currentUserID: currentUserID,
                            onRemoved: {
                                lists.removeAll { $0.id == list.id }
                            },
                            onUpdated: { updated in
                                if let index = lists.firstIndex(where: { $0.id == updated.id }) {
                                    lists[index] = updated
                                }
                            }
                        )
                    } label: {
                        CollaborativeCafeListTile(list: list)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
            .padding(.bottom, 6)
        }
    }

    private var emptyState: some View {
        Button {
            activeSheet = .create(accountID: currentUserID)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 44, height: 44)
                    .background(Color.mugshotSage.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start a cafe list")
                        .font(.headline)
                        .foregroundColor(.espressoBrown)
                    Text("Try a neighborhood crawl, a trip, or a coffee date list.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .foregroundColor(.tertiaryText)
            }
            .padding(14)
            .cardStyle()
        }
        .buttonStyle(.plain)
    }

    @MainActor
    private func load(for accountID: UUID) async {
        guard accountID == currentUserID else { return }
        resetStateIfNeeded(for: accountID)

        let scope = CollaborativeCafeListLoadScope(
            accountID: accountID,
            requestID: UUID()
        )
        activeLoadRequestID = scope.requestID
        isLoading = true
        defer {
            if scope.canApply(
                currentAccountID: currentUserID,
                activeRequestID: activeLoadRequestID
            ) {
                activeLoadRequestID = nil
                isLoading = false
            }
        }
        do {
            let service = CollaborativeCafeListService(
                client: try SupabaseClientProvider.shared.client()
            )
            let loadedLists = try await service.lists(accountID: accountID)
            try Task.checkCancellation()
            guard scope.canApply(
                currentAccountID: currentUserID,
                activeRequestID: activeLoadRequestID
            ), stateAccountID == accountID else { return }
            lists = loadedLists
            await PendingPlaceImportQueue.shared.cacheEligibleLists(
                loadedLists
                    .filter { $0.accessKind != .pendingInvitation }
                    .map {
                        ShareExtensionCafeListCacheEntry(
                            id: $0.id,
                            title: $0.title,
                            accountID: accountID,
                            canEdit: $0.canEditItems
                        )
                    }
            )
            hasLoaded = true
            errorMessage = nil
        } catch CollaborativeCafeListServiceError.accountScopeMismatch,
                is CancellationError {
            return
        } catch {
            guard scope.canApply(
                currentAccountID: currentUserID,
                activeRequestID: activeLoadRequestID
            ), stateAccountID == accountID else { return }
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func respond(to list: CollaborativeCafeList, accept: Bool) async {
        let accountID = currentUserID
        guard stateAccountID == accountID else { return }
        guard invitationActionID == nil else { return }
        invitationActionID = list.id
        defer {
            if currentUserID == accountID, invitationActionID == list.id {
                invitationActionID = nil
            }
        }
        do {
            let service = CollaborativeCafeListService(
                client: try SupabaseClientProvider.shared.client()
            )
            try await service.respond(
                to: list.id,
                accept: accept,
                accountID: accountID
            )
            guard currentUserID == accountID,
                  stateAccountID == accountID else { return }
            await loadAfterMutation(for: accountID)
        } catch CollaborativeCafeListServiceError.accountScopeMismatch,
                is CancellationError {
            return
        } catch {
            guard currentUserID == accountID,
                  stateAccountID == accountID else { return }
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func loadAfterMutation(for accountID: UUID) async {
        guard currentUserID == accountID,
              stateAccountID == accountID else { return }
        await load(for: accountID)
    }

    @MainActor
    private func resetStateIfNeeded(for accountID: UUID) {
        guard stateAccountID != accountID else { return }
        stateAccountID = accountID
        activeLoadRequestID = nil
        lists = []
        isLoading = false
        hasLoaded = false
        errorMessage = nil
        activeSheet = nil
        invitationActionID = nil
    }
}

private enum RootSheet: Identifiable {
    case create(accountID: UUID)

    var id: UUID {
        switch self {
        case let .create(accountID): accountID
        }
    }
}

private struct CafeListInvitationCard: View {
    let list: CollaborativeCafeList
    let actionsDisabled: Bool
    let showsProgress: Bool
    let onDecline: () -> Void
    let onAccept: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let identity = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            identity {
                MugshotAvatar(
                    name: list.inviter?.visibleName ?? list.owner.visibleName,
                    size: 42,
                    imageURL: list.inviter?.avatarURL ?? list.owner.avatarURL
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(list.title)
                        .font(.headline)
                        .foregroundColor(.espressoBrown)
                    Text(invitationDescription)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            CafeListActions {
                Button("Decline", action: onDecline)
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Decline invitation to \(list.title)")
                    .accessibilityHint("Removes this invitation")
                Button("Join", action: onAccept)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityLabel("Join \(list.title)")
                    .accessibilityHint(joinAccessibilityHint)
                if showsProgress {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Responding to invitation to \(list.title)")
                }
            }
            .disabled(actionsDisabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }

    private var invitationDescription: String {
        let inviter = list.inviter?.visibleName ?? list.owner.visibleName
        let role = list.invitedRole == "editor"
            ? "add, remove, and reorder cafes"
            : "view the list"
        return "\(inviter) invited you to \(role). Cafe details stay hidden until you join."
    }

    private var joinAccessibilityHint: String {
        list.invitedRole == "editor"
            ? "Accepts the invitation as an editor"
            : "Accepts the invitation as a viewer"
    }
}

private struct CollaborativeCafeListTile: View {
    let list: CollaborativeCafeList

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let photoURL = list.previewPhotoURL?.remoteTrimmedNonEmpty {
                Rectangle().fill(Color.sandBeige)
                    .frame(height: 104)
                    .overlay {
                        RemotePhotoImageView(
                            urlString: photoURL, placeholderSystemName: "map.fill", contentMode: .fill
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
            }
            list.visibility.audienceLabel

            Text(list.title)
                .font(.headline.weight(.bold))
                .foregroundColor(.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 6) {
                        VStack(alignment: .leading, spacing: 8) {
                            countLabels
                        }
                        Text(list.roleTitle)
                    }
                } else {
                    HStack(spacing: 10) {
                        countLabels
                        Spacer()
                        Text(list.roleTitle)
                    }
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color.roastBrown)
            .fixedSize(horizontal: false, vertical: true)

            if let address = list.previewAddress?.remoteTrimmedNonEmpty {
                Label(address, systemImage: "mappin.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: tileWidth, alignment: .leading)
        .frame(minHeight: 116, alignment: .topLeading)
        .padding(12)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityHint("Opens this cafe list")
    }

    @ViewBuilder
    private var countLabels: some View {
        Label("\(list.cafeCount)", systemImage: "cup.and.saucer.fill")
        if list.collaboratorCount > 0 {
            Label("\(list.collaboratorCount)", systemImage: "person.2.fill")
        }
    }

    private var tileWidth: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 260 : 218
    }

    private var accessibilitySummary: String {
        var parts = [
            list.title,
            "\(list.visibility.title) list",
            MugshotCount.cafes(list.cafeCount)
        ]
        if list.collaboratorCount > 0 {
            parts.append(
                "\(list.collaboratorCount) \(list.collaboratorCount == 1 ? "collaborator" : "collaborators")"
            )
        }
        parts.append(list.roleTitle)
        if let address = list.previewAddress?.remoteTrimmedNonEmpty {
            parts.append(address)
        }
        return parts.joined(separator: ", ")
    }
}

private extension CafeListVisibility {
    var audienceLabel: some View {
        Label(title, systemImage: visibilityIcon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.mugshotSageText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("List visibility, \(title)")
    }

    private var visibilityIcon: String {
        switch self {
        case .private: "lock.fill"
        case .friends: "person.2.fill"
        case .invited: "person.crop.circle.badge.checkmark"
        case .public: "globe.americas.fill"
        }
    }
}

/// A list summary has counts but may omit the actual places. A failed
/// read must not invite someone to add the first cafe to an existing list.
struct CafeListEmptyState: View {
    let confirmedEmpty: Bool
    let message: String

    var body: some View {
        if confirmedEmpty {
            MugsyEmptyStateView(placement: .sharedLists, title: "No cafes yet", message: message)
        } else {
            Text("Cafe details aren’t available right now.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CollaborativeCafeListDetailView: View {
    let initialList: CollaborativeCafeList
    @ObservedObject var dataManager: DataManager
    let currentUserID: UUID
    let onRemoved: () -> Void
    let onUpdated: (CollaborativeCafeList) -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.dismiss) private var dismiss
    @State private var list: CollaborativeCafeList
    @State private var isLoading = true
    @State private var activeReadID: UUID?
    @State private var needsListRefresh = false
    @State private var isMutating = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var visibilityNotice: String?
    @State private var activeSheet: DetailSheet?
    @State private var confirmation: DetailConfirmation?
    @State private var presentedCafe: Cafe?

    init(
        initialList: CollaborativeCafeList,
        dataManager: DataManager,
        currentUserID: UUID,
        onRemoved: @escaping () -> Void,
        onUpdated: @escaping (CollaborativeCafeList) -> Void
    ) {
        self.initialList = initialList
        self.dataManager = dataManager
        self.currentUserID = currentUserID
        self.onRemoved = onRemoved
        self.onUpdated = onUpdated
        _list = State(initialValue: initialList)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    list.visibility.audienceLabel
                        .padding(.horizontal, DesignSystem.Space.md)
                        .padding(.top, DesignSystem.Space.sm)
                    MugshotScreenHeader(list.title, subtitle: list.description)
                }

                summaryMetrics
                    .padding(.horizontal, 16)

                if !list.socialActionsAvailable {
                    InlineCafeListNotice(
                        title: "This list is view-only right now",
                        message: "Your current account status keeps social changes paused."
                    )
                    .padding(.horizontal, 16)
                }

                if let statusMessage, errorMessage == nil, !isMutating {
                    InlineCafeListNotice(
                        title: "Cafe list updated",
                        message: statusMessage,
                        style: .success
                    )
                    .padding(.horizontal, 16)
                }

                if let errorMessage, activeSheet != .addCafe, activeSheet != .invite {
                    InlineCafeListNotice(
                        title: "Check this list",
                        message: errorMessage,
                        actionTitle: "Reload"
                    ) {
                        Task { await load() }
                    }
                    .disabled(isLoading)
                    .padding(.horizontal, 16)
                }

                if isLoading, list.items == nil {
                    MugshotLoadingState(layout: .journal, count: 3, label: "Loading cafes in this list")
                        .padding(.horizontal, 16)
                } else if !list.canViewItems {
                    invitationPrivacyState
                        .padding(.horizontal, 16)
                } else {
                    detailContent
                }
            }
            .frame(maxWidth: 720)
            .padding(.bottom, 40)
        }
        .background(Color.creamWhite)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let visibilityNotice {
                HStack(spacing: 0) {
                    MugshotFormError(
                        message: visibilityNotice,
                        identifier: "list.visibility.notice",
                        title: "Visibility"
                    )
                    Button {
                        self.visibilityNotice = nil
                    } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Dismiss visibility notice")
                    .foregroundStyle(Color.roastBrown)
                    .padding(.trailing, DesignSystem.Space.xs)
                }
                .background(Color.sandBeige)
            }
        }
        .navigationTitle("Cafe list")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .task(id: list.id) { await load() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addCafe:
                CafeListCafePicker(
                    dataManager: dataManager,
                    existingCafeIDs: Set(list.resolvedItems.map(\.cafeID)),
                    currentUserID: currentUserID
                ) { cafe in
                    await add(cafe)
                    return errorMessage
                }
            case .invite:
                CafeListFriendPicker(
                    existingMemberIDs: Set(list.resolvedMembers.compactMap { $0.person.userID })
                ) { friend, role in
                    try await invite(friend: friend, role: role)
                }
            case .edit:
                CafeListEditorSheet(mode: .edit(list), accountID: currentUserID) { updated, requested in
                    activeSheet = nil
                    statusMessage = nil
                    errorMessage = nil
                    apply(updated)
                    // Publication can return a different audience from the
                    // editor's selection. Always show the confirmed value.
                    if updated.visibility != requested {
                        visibilityNotice = "You chose \(requested.title). The saved list is \(updated.visibility.title)."
                    }
                }
            case .transfer:
                CafeListTransferSheet(
                    list: list,
                    onTransfer: { userID in try await transfer(to: userID) }
                )
            }
        }
        .sheet(item: $presentedCafe) { cafe in
            CafeDetailView(cafe: cafe, dataManager: dataManager)
        }
        .alert(item: $confirmation) { confirmation in
            Alert(
                title: Text(confirmation.title),
                message: Text(confirmation.message),
                primaryButton: .destructive(Text(confirmation.actionTitle)) {
                    Task { await perform(confirmation) }
                },
                secondaryButton: .cancel()
            )
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if list.canManage || list.canLeave {
            MugshotToolbarAction(placement: .topBarTrailing) {
                Menu {
                    if list.canManage {
                        Button {
                            activeSheet = .edit
                        } label: {
                            Label("Edit list", systemImage: "pencil")
                        }
                        if list.canTransfer {
                            Button {
                                activeSheet = .transfer
                            } label: {
                                Label("Transfer ownership", systemImage: "person.2.arrow.trianglehead.counterclockwise")
                            }
                        }
                        Button(role: .destructive) {
                            confirmation = .deleteList
                        } label: {
                            Label("Delete list", systemImage: "trash")
                        }
                    }
                    if list.canLeave {
                        Button(role: .destructive) {
                            confirmation = .leaveList
                        } label: {
                            Label("Leave list", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(isMutating)
                .menuStyle(.button)
                .accessibilityLabel("Cafe list actions")
            }
        }
    }

    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if list.resolvedItems.contains(where: { $0.coordinate != nil }) {
                HydratedCafeListMapPreview(items: list.resolvedItems)
                    .padding(.horizontal, 16)
            }

            if list.canEditItems || list.canManage {
                CafeListActions {
                    if list.canEditItems {
                        Button {
                            activeSheet = .addCafe
                        } label: {
                            Label("Add cafe", systemImage: "plus")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    if list.canManage {
                        Button {
                            activeSheet = .invite
                        } label: {
                            Label("Invite", systemImage: "person.badge.plus")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                    if isMutating {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel("Updating cafe list")
                    }
                }
                .padding(.horizontal, 16)
                .disabled(isMutating)
            }

            cafeSection
            collaboratorSection
        }
    }

    private var cafeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MugshotSectionTitle(
                title: "Cafes",
                subtitle: list.canEditItems
                    ? "Editors can add, remove, and reorder stops."
                    : "Your shared route, in order."
            )
            .padding(.horizontal, 16)

            if list.resolvedItems.isEmpty {
                CafeListEmptyState(
                    confirmedEmpty: list.items != nil && list.cafeCount == 0 && !needsListRefresh,
                    message: list.canEditItems
                        ? "Add the first cafe to begin this list."
                        : "An editor hasn’t added a cafe yet."
                )
                .padding(.horizontal, 16)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(Array(list.resolvedItems.enumerated()), id: \.element.id) { index, item in
                        CollaborativeCafeListItemRow(
                            item: item,
                            index: index,
                            itemCount: list.resolvedItems.count,
                            canEdit: list.canEditItems,
                            isWorking: isMutating,
                            onOpen: { presentedCafe = item.localCafe },
                            onMoveUp: { Task { await move(item, to: index - 1) } },
                            onMoveDown: { Task { await move(item, to: index + 1) } },
                            onRemove: { confirmation = .removeItem(item.id, item.cafeName) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var collaboratorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MugshotSectionTitle(
                title: "People",
                subtitle: list.canManage
                    ? "Owners manage roles. People choose whether to join."
                    : "People who accepted this list."
            )
            .padding(.horizontal, 16)

            CafeListOwnerRow(owner: list.owner)
                .padding(.horizontal, 16)

            ForEach(Array(list.resolvedMembers.enumerated()), id: \.offset) { _, member in
                CafeListMemberRow(
                    member: member,
                    isWorking: isMutating,
                    onSetRole: { role in Task { await setRole(member, role: role) } },
                    onRemove: {
                        guard let userID = member.person.userID else { return }
                        confirmation = member.isPending
                            ? .cancelInvitation(userID, member.person.visibleName)
                            : .removeMember(userID, member.person.visibleName)
                    }
                )
                .padding(.horizontal, 16)
            }

            if list.resolvedMembers.isEmpty {
                Text(emptyPeopleMessage)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .padding(.horizontal, 16)
            }
        }
    }

    private var emptyPeopleMessage: String {
        if list.members == nil || list.collaboratorCount > 0 || needsListRefresh {
            return "Member details aren’t available right now."
        }
        return list.canManage ? "You can invite a friend whenever you’re ready." : "No other collaborators to show."
    }

    private var summaryMetrics: some View {
        let layout = textSize >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            metric("\(list.cafeCount)", label: list.cafeCount == 1 ? "cafe" : "cafes", icon: "cup.and.saucer.fill")
            metric(
                "\(list.collaboratorCount)",
                label: list.collaboratorCount == 1 ? "collaborator" : "collaborators",
                icon: "person.2.fill"
            )
            metric(list.roleTitle, label: "your access", icon: roleIcon)
        }
    }

    private var invitationPrivacyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.mugshotSageText)
            Text("Cafe details stay private until you join")
                .font(.headline)
                .foregroundColor(.espressoBrown)
            Text("Return to Cafe lists to accept or decline this invitation. Mugshot won’t add you automatically.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .cardStyle()
    }

    private var roleIcon: String {
        switch list.currentRole {
        case "owner": "crown.fill"
        case "editor": "pencil"
        default: "eye.fill"
        }
    }

    private func metric(_ value: String, label: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(value, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
            Text(label)
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func load() async {
        let readID = UUID()
        activeReadID = readID
        isLoading = true
        defer {
            if activeReadID == readID { finishRead() }
        }
        do {
            let loaded = try await makeService().list(
                id: list.id,
                accountID: currentUserID
            )
            guard activeReadID == readID, !Task.isCancelled else { return }
            apply(loaded)
            errorMessage = nil
        } catch {
            guard activeReadID == readID, !Task.isCancelled else { return }
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func reloadAfterMutation(message: String) async {
        do {
            let loaded = try await makeService().list(
                id: list.id,
                accountID: currentUserID
            )
            apply(loaded)
            statusMessage = message
            errorMessage = nil
        } catch {
            // A confirmed change can make the previous empty list obsolete.
            needsListRefresh = true
            statusMessage = nil
            let reason = MugshotUserFacingError.message(for: error, context: .loading)
            errorMessage = "\(message) The list couldn’t refresh. \(reason)"
        }
    }

    @MainActor
    private func finishRead() {
        activeReadID = nil
        isLoading = false
    }

    @MainActor
    private func beginMutation() {
        finishRead()
        isMutating = true
        errorMessage = nil
        statusMessage = nil
    }

    @MainActor
    private func add(_ cafe: Cafe) async {
        guard !isMutating else { return }
        beginMutation()
        defer { isMutating = false }
        do {
            let client = try SupabaseClientProvider.shared.client()
            let remoteCafe = try await CafeService(client: client).findOrCreateCafe(from: cafe)
            dataManager.upsertRemoteCafe(remoteCafe)
            try await CollaborativeCafeListService(client: client).add(
                cafeID: remoteCafe.id,
                to: list.id,
                accountID: currentUserID
            )
            activeSheet = nil
            await reloadAfterMutation(message: "\(remoteCafe.name) was added.")
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func invite(friend: SocialConnection, role: String) async throws {
        // Done dismisses the picker, but the list still owns the response.
        guard !isMutating else { throw CancellationError() }
        beginMutation()
        defer { isMutating = false }
        do {
            try await makeService().invite(
                userID: friend.userID,
                to: list.id,
                role: role,
                accountID: currentUserID
            )
            await reloadAfterMutation(message: "Invitation sent to \(friend.displayName).")
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
            throw error
        }
    }

    private func transfer(to userID: UUID) async throws {
        let updated = try await makeService().transfer(
            listID: list.id,
            to: userID,
            accountID: currentUserID
        )
        await MainActor.run {
            activeSheet = nil
            apply(updated)
            statusMessage = "Ownership was transferred. You’re now an editor."
        }
    }

    @MainActor
    private func move(_ item: CollaborativeCafeListItem, to position: Int) async {
        guard !isMutating, position >= 0, position < list.resolvedItems.count else { return }
        beginMutation()
        defer { isMutating = false }
        do {
            try await makeService().move(
                itemID: item.id,
                to: position,
                accountID: currentUserID
            )
            await reloadAfterMutation(message: "Cafe order updated.")
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func setRole(_ member: CollaborativeCafeListMember, role: String) async {
        guard !isMutating, let userID = member.person.userID else { return }
        beginMutation()
        defer { isMutating = false }
        do {
            try await makeService().setRole(
                listID: list.id,
                userID: userID,
                role: role,
                accountID: currentUserID
            )
            await reloadAfterMutation(message: "\(member.person.visibleName) is now a\(role == "editor" ? "n" : "") \(role).")
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func perform(_ confirmation: DetailConfirmation) async {
        guard !isMutating else { return }
        beginMutation()
        defer { isMutating = false }
        do {
            let service = try makeService()
            switch confirmation {
            case .removeItem(let itemID, let name):
                try await service.remove(itemID: itemID, accountID: currentUserID)
                await reloadAfterMutation(message: "\(name) was removed from this list.")
            case .removeMember(let userID, let name):
                try await service.removeMember(
                    listID: list.id,
                    userID: userID,
                    accountID: currentUserID
                )
                await reloadAfterMutation(message: "\(name) was removed from this list.")
            case .cancelInvitation(let userID, let name):
                try await service.cancelInvitation(
                    listID: list.id,
                    userID: userID,
                    accountID: currentUserID
                )
                await reloadAfterMutation(message: "\(name)’s invitation was cancelled.")
            case .leaveList:
                try await service.leave(listID: list.id, accountID: currentUserID)
                onRemoved()
                dismiss()
            case .deleteList:
                try await service.delete(listID: list.id, accountID: currentUserID)
                onRemoved()
                dismiss()
            }
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }

    @MainActor
    private func apply(_ updated: CollaborativeCafeList) {
        // The original detail read can finish after an edit or transfer.
        // Its earlier audience must not replace a confirmed response.
        finishRead()
        needsListRefresh = false
        visibilityNotice = nil
        list = updated
        onUpdated(updated)
    }

    private func makeService() throws -> CollaborativeCafeListService {
        CollaborativeCafeListService(client: try SupabaseClientProvider.shared.client())
    }
}

private enum DetailSheet: String, Identifiable {
    case addCafe
    case invite
    case edit
    case transfer
    var id: String { rawValue }
}

private enum DetailConfirmation: Identifiable {
    case removeItem(UUID, String)
    case removeMember(UUID, String)
    case cancelInvitation(UUID, String)
    case leaveList
    case deleteList

    var id: String {
        switch self {
        case .removeItem(let id, _): "remove-item-\(id)"
        case .removeMember(let id, _): "remove-member-\(id)"
        case .cancelInvitation(let id, _): "cancel-invitation-\(id)"
        case .leaveList: "leave"
        case .deleteList: "delete"
        }
    }

    var title: String {
        switch self {
        case .removeItem(_, let name): "Remove \(name)?"
        case .removeMember(_, let name): "Remove \(name)?"
        case .cancelInvitation(_, let name): "Cancel \(name)’s invitation?"
        case .leaveList: "Leave this cafe list?"
        case .deleteList: "Delete this cafe list?"
        }
    }

    var message: String {
        switch self {
        case .removeItem:
            "The cafe leaves the shared route. It stays in everyone’s personal journal and Saved areas."
        case .removeMember:
            "They’ll lose access, but cafes they added stay on the list with privacy-safe provenance."
        case .cancelInvitation:
            "They won’t be able to accept this invitation. You can invite them again later."
        case .leaveList:
            "You’ll lose access. Cafes you added remain on the shared list."
        case .deleteList:
            "The list, its invitations, and its ordering will be permanently removed. Personal cafe saves and journal entries are not affected."
        }
    }

    var actionTitle: String {
        switch self {
        case .removeItem, .removeMember: "Remove"
        case .cancelInvitation: "Cancel invitation"
        case .leaveList: "Leave"
        case .deleteList: "Delete"
        }
    }
}

private struct CollaborativeCafeListItemRow: View {
    let item: CollaborativeCafeListItem
    let index: Int
    let itemCount: Int
    let canEdit: Bool
    let isWorking: Bool
    let onOpen: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onOpen) {
                let layout = textSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    Group {
                        if let photoURL = item.photoURL?.remoteTrimmedNonEmpty {
                            RemotePhotoImageView(
                                urlString: photoURL,
                                placeholderSystemName: "cup.and.saucer.fill",
                                contentMode: .fill
                            )
                        } else {
                            MugsyPhotoPlaceholderView(
                                scene: MugsySceneResolver.cafePhoto(
                                    stableID: item.cafeID.uuidString,
                                    origin: .sharedList,
                                    isFavorite: item.isFavorite,
                                    wantToTry: item.wantToTry,
                                    hasVisited: false
                                ),
                                style: .thumbnail,
                                photoDescription: "No cafe photo yet"
                            )
                        }
                    }
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.cafeName)
                            .font(.headline)
                            .foregroundColor(.espressoBrown)
                            .multilineTextAlignment(.leading)
                        if let location = item.displayLocation {
                            Text(location)
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let note = item.note?.remoteTrimmedNonEmpty {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Added by \(item.contributor.attributionName)")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                        if item.isFavorite || item.wantToTry {
                            let states = [item.isFavorite ? "Favorite" : nil, item.wantToTry ? "Want to Try" : nil]
                            Text(states.compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.mugshotSageText)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(openAccessibilityLabel)
            .accessibilityHint("Opens cafe details")

            if canEdit {
                Menu {
                    Button(action: onMoveUp) {
                        Label("Move earlier", systemImage: "arrow.up")
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("Move \(item.cafeName) earlier")
                    Button(action: onMoveDown) {
                        Label("Move later", systemImage: "arrow.down")
                    }
                    .disabled(index >= itemCount - 1)
                    .accessibilityLabel("Move \(item.cafeName) later")
                    Divider()
                    Button(role: .destructive, action: onRemove) {
                        Label("Remove from list", systemImage: "trash")
                    }
                    .accessibilityLabel("Remove \(item.cafeName) from list")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .disabled(isWorking)
                .accessibilityLabel("Actions for \(item.cafeName)")
            } else {
                Text("\(index + 1)")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.tertiaryText)
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var openAccessibilityLabel: String {
        var parts = [item.cafeName]
        if let location = item.displayLocation {
            parts.append(location)
        }
        if let note = item.note?.remoteTrimmedNonEmpty {
            parts.append(note)
        }
        parts.append("Added by \(item.contributor.attributionName)")
        if item.isFavorite {
            parts.append("Favorite")
        }
        if item.wantToTry {
            parts.append("Want to Try")
        }
        return parts.joined(separator: ", ")
    }
}

/// At accessibility sizes a name needs the full row. Keep the avatar
/// and its action together so neither competes with the name or role.
private struct CafeListPersonLine<Accessory: View>: View {
    let name: String
    let avatarURL: String?
    let detail: String
    @ViewBuilder var accessory: () -> Accessory

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                MugshotAvatar(name: name, size: 42, imageURL: avatarURL)
                    .accessibilityHidden(true)
                if textSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                } else {
                    identity
                }
                accessory()
            }
            if textSize.isAccessibilitySize { identity }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
            Text(detail)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.roastBrown)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CafeListOwnerRow: View {
    let owner: CafeListPerson

    var body: some View {
        CafeListPersonLine(name: owner.visibleName, avatarURL: owner.avatarURL, detail: "Owner") {
            Image(systemName: "crown.fill")
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct CafeListMemberRow: View {
    let member: CollaborativeCafeListMember
    let isWorking: Bool
    let onSetRole: (String) -> Void
    let onRemove: () -> Void

    var body: some View {
        CafeListPersonLine(
            name: member.person.visibleName,
            avatarURL: member.person.avatarURL,
            detail: member.isPending ? "\(member.roleTitle) · Invitation pending" : member.roleTitle
        ) {
            if member.canChangeRole || member.canRemove,
               member.person.userID != nil {
                Menu {
                    if member.canChangeRole {
                        Button {
                            onSetRole("viewer")
                        } label: {
                            Label("Make viewer", systemImage: member.role == "viewer" ? "checkmark" : "eye")
                        }
                        Button {
                            onSetRole("editor")
                        } label: {
                            Label("Make editor", systemImage: member.role == "editor" ? "checkmark" : "pencil")
                        }
                    }
                    if member.canRemove {
                        Divider()
                        Button(role: .destructive, action: onRemove) {
                            Label(member.isPending ? "Cancel invitation" : "Remove collaborator", systemImage: "person.crop.circle.badge.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .disabled(isWorking)
                .accessibilityLabel("Actions for \(member.person.visibleName)")
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct HydratedCafeListMapPreview: View {
    let items: [CollaborativeCafeListItem]

    var body: some View {
        Map {
            ForEach(items.filter { $0.coordinate != nil }) { item in
                Marker(
                    item.cafeName,
                    systemImage: "cup.and.saucer.fill",
                    coordinate: item.coordinate!
                )
                .tint(Color.mugshotSage)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
        .frame(height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .topLeading) {
            Label("List map", systemImage: "map.fill")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.espressoBrown)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map showing \(MugshotCount.cafes(items.filter { $0.coordinate != nil }.count)) in this list")
    }
}

private enum CafeListEditorMode {
    case create
    case edit(CollaborativeCafeList)

    var title: String {
        switch self {
        case .create: "New cafe list"
        case .edit: "Edit cafe list"
        }
    }
}

private struct CafeListEditorSheet: View {
    let mode: CafeListEditorMode
    let accountID: UUID
    let onSaved: (CollaborativeCafeList, CafeListVisibility) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingName: Bool
    @State private var title: String
    @State private var description: String
    @State private var visibility: CafeListVisibility
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        mode: CafeListEditorMode,
        accountID: UUID,
        onSaved: @escaping (CollaborativeCafeList, CafeListVisibility) -> Void
    ) {
        self.mode = mode
        self.accountID = accountID
        self.onSaved = onSaved
        switch mode {
        case .create:
            _title = State(initialValue: "")
            _description = State(initialValue: "")
            _visibility = State(initialValue: .private)
        case .edit(let list):
            _title = State(initialValue: list.title)
            _description = State(initialValue: list.description ?? "")
            _visibility = State(initialValue: list.visibility)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: DesignSystem.Space.xxs) {
                        Text(nameGuidance)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("Weekend coffee crawl", text: nameInput, axis: .vertical)
                            .focused($editingName)
                            .lineLimit(1...4)
                            .submitLabel(.done)
                            .mugshotInput()
                            .accessibilityLabel("List name, required")
                    }

                    VStack(alignment: .leading, spacing: DesignSystem.Space.xxs) {
                        Text(noteGuidance)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("Why these cafes?", text: $description, axis: .vertical)
                            .lineLimit(2...4)
                            .mugshotInput()
                            .accessibilityLabel("Optional note")
                    }
                }

                Section("Who can see it") {
                    MugshotFormPicker(
                        title: "Visibility", selection: $visibility,
                        selectedTitle: visibility.title
                    ) {
                        ForEach(CafeListVisibility.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    if case .edit = mode, visibility == .friends || visibility == .invited {
                        Text("Saving edits can leave this list Private. Check the saved visibility.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(visibilityExplanation)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .disabled(isSaving)
            .scrollDismissesKeyboard(.interactively)
            .contentMargins(.top, DesignSystem.Space.sm, for: .scrollContent)
            .safeAreaPadding(.bottom, DesignSystem.Space.xl)
            .mugshotKeyboardControls()
            .safeAreaInset(edge: .top, spacing: 0) {
                if let errorMessage {
                    MugshotFormError(message: errorMessage, identifier: "list.editor.error")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") {
                        Task { await save() }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    // A wrapping field inserts a newline on Return, replacing any
    // selection. Leave the original name intact in both cases.
    private var nameInput: Binding<String> {
        Binding(get: { title }, set: { next in
            if let newline = next.firstIndex(of: "\n"),
               next.count <= title.count + 1,
               title.hasPrefix(next[..<newline]),
               title.hasSuffix(next[next.index(after: newline)...]) {
                editingName = false
            } else {
                title = next
            }
        })
    }

    private var nameGuidance: String {
        let length = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        if length > 80 { return "Shorten the name to 80 characters or fewer." }
        if length == 0 { return "Name required · 0/80" }
        return "List name · \(length)/80"
    }

    private var noteGuidance: String {
        if description.count > 280 { return "Shorten the note to 280 characters or fewer." }
        return "Optional note · \(description.count)/280"
    }

    private var canSave: Bool {
        !isSaving
            && !(title.remoteTrimmedNonEmpty?.isEmpty ?? true)
            && title.trimmingCharacters(in: .whitespacesAndNewlines).count <= 80
            && description.count <= 280
    }

    private var visibilityExplanation: String {
        let audience: String
        switch visibility {
        case .private:
            audience = "Only you and accepted collaborators can see the cafes. People you invite can see the invitation."
        case .friends:
            audience = "Your friends can view the cafes. Only you and accepted editors can change them."
        case .invited:
            audience = "Invited people can see the cafes once they accept."
        case .public:
            return "Anyone can view a public list. Saving turns on sharing by link and comments. Signed-in people can follow, copy and save cafes."
        }

        guard case .edit(let existing) = mode else { return audience }
        let link = existing.visibility == .public ? " The public link will stop working." : ""
        return audience + link
    }

    @MainActor
    private func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let service = CollaborativeCafeListService(
                client: try SupabaseClientProvider.shared.client()
            )
            let saved: CollaborativeCafeList
            switch mode {
            case .create:
                saved = try await service.create(
                    title: title,
                    description: description,
                    visibility: visibility,
                    accountID: accountID
                )
            case .edit(let list):
                saved = try await service.update(
                    id: list.id,
                    title: title,
                    description: description,
                    visibility: visibility,
                    accountID: accountID
                )
            }
            onSaved(saved, visibility)
        } catch {
            let message = MugshotUserFacingError.message(for: error, context: .social)
            if case .create = mode, visibility == .public {
                // The service creates a private list before requesting publication.
                errorMessage = message + " Check Saved first. A private copy may already exist."
            } else if case .edit = mode {
                errorMessage = message + " Some changes may already be saved. Check the list and its visibility first."
            } else {
                errorMessage = message
            }
        }
    }
}

private struct CafeListTransferSheet: View {
    let list: CollaborativeCafeList
    let onTransfer: (UUID) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedMember: CollaborativeCafeListMember?
    @State private var transferringTo: UUID?
    @State private var errorMessage: String?

    private var isTransferring: Bool { transferringTo != nil }

    private var candidates: [CollaborativeCafeListMember] {
        list.resolvedMembers.filter { $0.isAccepted && $0.person.userID != nil }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("The new owner can edit the list, manage people, transfer it again, or delete it. You’ll remain as an editor.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }

                Section("People who joined") {
                    ForEach(Array(candidates.enumerated()), id: \.offset) { _, member in
                        Button {
                            selectedMember = member
                        } label: {
                            CafeListPersonLine(
                                name: member.person.visibleName,
                                avatarURL: member.person.avatarURL,
                                detail: member.roleTitle
                            ) {
                                if transferringTo == member.person.userID {
                                    ProgressView().accessibilityLabel("Transferring ownership…")
                                } else {
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(Color.mugshotSageText)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityHint("Asks you to confirm the new owner")
                        .disabled(isTransferring)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let errorMessage {
                    MugshotFormError(message: errorMessage, identifier: "list.transfer.error", title: "Transfer issue")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .navigationTitle(isTransferring ? "Transferring…" : "Transfer ownership")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }.disabled(isTransferring)
                }
            }
            .interactiveDismissDisabled(isTransferring)
            .alert(item: $selectedMember) { member in
                Alert(
                    title: Text("Make \(member.person.visibleName) the owner?"),
                    message: Text("This takes effect immediately. You’ll remain an editor."),
                    primaryButton: .destructive(Text("Transfer")) {
                        Task { await transfer(member) }
                    },
                    secondaryButton: .cancel()
                )
            }
        }
    }

    @MainActor
    private func transfer(_ member: CollaborativeCafeListMember) async {
        guard !isTransferring, let userID = member.person.userID else { return }
        transferringTo = userID
        errorMessage = nil
        defer { transferringTo = nil }
        do {
            try await onTransfer(userID)
            dismiss()
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .social)
        }
    }
}

private struct CafeListCafePicker: View {
    @ObservedObject var dataManager: DataManager
    let existingCafeIDs: Set<UUID>
    let currentUserID: UUID
    let onSelect: (Cafe) async -> String?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var searchService = MapSearchService()
    @StateObject private var locationManager = LocationManager()
    @State private var query = ""
    @State private var resolvingSuggestion: String?
    @State private var isAdding = false
    @State private var addError: String?

    private var searchRegion: MKCoordinateRegion {
        if let coordinate = locationManager.location?.coordinate {
            return MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
            )
        }
        if let coordinate = dataManager.appData.cafes.compactMap(\.location).first {
            return MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
            )
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
            span: MKCoordinateSpan(latitudeDelta: 35, longitudeDelta: 55)
        )
    }

    private var availableLocalCafes: [Cafe] {
        dataManager.appData.cafes.filter { cafe in
            !existingCafeIDs.contains(cafe.remoteCafeId ?? cafe.id)
        }
    }

    private var hasCompletedSearch: Bool {
        guard let query = query.remoteTrimmedNonEmpty else { return false }
        return searchService.completedQuery == MapSearchService.correctedSearchQuery(query)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Color.mugshotSageText)
                            .accessibilityHidden(true)
                        TextField("Search", text: $query)
                            .accessibilityLabel("Search any city or cafe")
                            .submitLabel(.search)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .onSubmit {
                                searchService.search(query: query, region: searchRegion, immediately: true)
                            }
                    }
                } footer: {
                    Text("Enter a city or cafe name to search beyond your journal.")
                        .foregroundStyle(Color.roastBrown)
                }

                if query.remoteTrimmedNonEmpty == nil {
                    Section("Your cafes") {
                        if availableLocalCafes.isEmpty {
                            Text("Search above to add somewhere new.")
                                .foregroundStyle(Color.roastBrown)
                        } else {
                            ForEach(availableLocalCafes) { cafe in
                                cafeButton(cafe)
                            }
                        }
                    }
                } else {
                    if searchService.isSearching || searchService.isUpdatingSuggestions {
                        Section {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Finding cafes…")
                                    .foregroundStyle(Color.roastBrown)
                            }
                        }
                    }

                    if searchService.searchError != nil {
                        Section {
                            Text("Cafe search couldn’t finish. Check your connection and tap Search to try again.")
                                .foregroundStyle(Color.roastBrown)
                                .accessibilityIdentifier("list.cafe.searchError")
                        }
                    }

                    if !searchService.completions.isEmpty,
                       searchService.searchResults.isEmpty {
                        Section("Suggestions") {
                            ForEach(searchService.completions.prefix(6), id: \.self) { completion in
                                Button {
                                    resolvingSuggestion = completion.title
                                    Task {
                                        if let item = await searchService.resolve(
                                            completion: completion,
                                            region: searchRegion
                                        ) {
                                            choose(item)
                                        }
                                        resolvingSuggestion = nil
                                    }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(completion.title)
                                                .fontWeight(.semibold)
                                                .foregroundColor(.espressoBrown)
                                            if !completion.subtitle.isEmpty {
                                                Text(completion.subtitle)
                                                    .font(.caption)
                                                    .foregroundStyle(Color.roastBrown)
                                            }
                                        }
                                        Spacer()
                                        if resolvingSuggestion == completion.title {
                                            ProgressView().controlSize(.small)
                                        }
                                    }
                                }
                                .disabled(resolvingSuggestion != nil)
                            }
                        }
                    }

                    if !searchService.searchResults.isEmpty {
                        Section("Places") {
                            ForEach(searchService.searchResults, id: \.self) { item in
                                Button { choose(item) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name ?? "Cafe")
                                            .fontWeight(.semibold)
                                            .foregroundColor(.espressoBrown)
                                        let subtitle = MapSearchService.subtitle(for: item)
                                        if !subtitle.isEmpty {
                                            Text(subtitle)
                                                .font(.caption)
                                                .foregroundStyle(Color.roastBrown)
                                        }
                                    }
                                }
                            }
                        }
                    } else if hasCompletedSearch, searchService.searchError == nil,
                              !searchService.isSearching, !searchService.isUpdatingSuggestions,
                              searchService.completions.isEmpty {
                        Section {
                            Text("No cafes matched yet. Try a full place name, neighborhood, or city.")
                                .foregroundStyle(Color.roastBrown)
                        }
                    }
                }
            }
            .disabled(isAdding)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let addError {
                    MugshotFormError(message: addError, identifier: "list.cafe.addError", title: "Couldn’t add cafe")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .navigationTitle(isAdding ? "Adding cafe…" : "Add a cafe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: query) {
                let value = query
                guard value.remoteTrimmedNonEmpty != nil else {
                    searchService.cancelSearch()
                    return
                }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, query == value else { return }
                searchService.search(query: value, region: searchRegion, immediately: true)
            }
            .onAppear {
                searchService.activate(scope: .user(currentUserID))
            }
        }
    }

    private func cafeButton(_ cafe: Cafe) -> some View {
        Button {
            addToList(cafe)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(cafe.consumerDisplayName)
                    .fontWeight(.semibold)
                    .foregroundColor(.espressoBrown)
                if !cafe.address.isEmpty {
                    Text(cafe.address)
                        .font(.caption)
                        .foregroundStyle(Color.roastBrown)
                }
            }
        }
    }

    private func choose(_ item: MKMapItem) {
        guard !isAdding else { return }
        let cafe = dataManager.findOrCreateCafe(from: item)
        searchService.recordRecent(item)
        addToList(cafe)
    }

    private func addToList(_ cafe: Cafe) {
        guard !isAdding else { return }
        isAdding = true
        addError = nil
        Task {
            // The list owns the write and dismisses this sheet on success.
            // A failed request leaves the picker above the list's own error.
            addError = await onSelect(cafe)
            isAdding = false
        }
    }
}

private struct CafeListFriendPicker: View {
    let existingMemberIDs: Set<UUID>
#if DEBUG
    var previewFriends: [SocialConnection]?
#endif
    let onSelect: (SocialConnection, String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var friends: [SocialConnection] = []
    @State private var role = "viewer"
    @State private var query = ""
    @State private var isLoading = true
    @State private var invitingFriendID: UUID?
    @State private var errorMessage: String?

    private var availableFriends: [SocialConnection] {
        let candidates = friends.filter { !existingMemberIDs.contains($0.userID) }
        guard let search = query.remoteTrimmedNonEmpty?.localizedLowercase else { return candidates }
        return candidates.filter {
            $0.displayName.localizedLowercase.contains(search)
                || $0.username.localizedLowercase.contains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                roleSelection
                    .disabled(invitingFriendID != nil)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    .listRowSeparator(.hidden)

                Section("Friends") {
                    friendResults
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let errorMessage, !friends.isEmpty {
                    MugshotFormError(message: errorMessage, identifier: "list.invite.error", title: "Invitation issue")
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search"
            )
            .background(Color.creamWhite)
            .navigationTitle("Invite a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await loadFriends() }
        }
    }

    private var roleSelection: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Space.xs) {
            Text("Role")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(["viewer", "editor"], id: \.self) { option in
                Button {
                    role = option
                } label: {
                    HStack(spacing: 8) {
                        Text(option == "editor" ? "Can edit" : "Can view")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .opacity(role == option ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(role == option ? .isSelected : [])
            }
            Text("Tap a friend to invite them. Editors can add, remove and reorder cafes. Viewers can only read.")
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var friendResults: some View {
        if isLoading, friends.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("Finding your friends…")
                    .foregroundStyle(Color.roastBrown)
            }
        } else if let errorMessage, friends.isEmpty {
            Text(errorMessage)
                .foregroundStyle(Color.roastBrown)
                .accessibilityIdentifier("list.friends.loadError")
        } else if availableFriends.isEmpty {
            Text(query.remoteTrimmedNonEmpty == nil
                ? "Everyone available has already been invited."
                : "No friends match that search.")
                .foregroundStyle(Color.roastBrown)
        } else {
            ForEach(availableFriends) { friend in
                Button {
                    invite(friend)
                } label: {
                    CafeListPersonLine(
                        name: friend.displayName,
                        avatarURL: friend.avatarURL,
                        detail: "@\(friend.username)"
                    ) {
                        if invitingFriendID == friend.userID {
                            ProgressView().accessibilityLabel("Sending invitation…")
                        } else {
                            Image(systemName: "person.badge.plus")
                                .foregroundStyle(Color.mugshotSageText)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityHint(role == "editor" ? "Invites as an editor" : "Invites as a viewer")
                .disabled(invitingFriendID != nil)
            }
        }
    }

    @MainActor
    private func loadFriends() async {
        isLoading = true
        defer { isLoading = false }
#if DEBUG
        if let previewFriends {
            friends = previewFriends
            return
        }
#endif
        do {
            friends = try await SocialDiscoveryService(
                client: try SupabaseClientProvider.shared.client()
            ).connections(kind: "friends")
            errorMessage = nil
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    private func invite(_ friend: SocialConnection) {
        guard invitingFriendID == nil else { return }
        invitingFriendID = friend.userID
        errorMessage = nil
        Task {
            do {
                try await onSelect(friend, role)
                dismiss()
            } catch {
                errorMessage = MugshotUserFacingError.message(for: error, context: .social)
                invitingFriendID = nil
            }
        }
    }
}

enum InlineCafeListNoticeStyle {
    case warning
    case success
}

struct InlineCafeListNotice: View {
    let title: String
    let message: String
    var actionTitle: String?
    var style: InlineCafeListNoticeStyle = .warning
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: style == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(style == .success ? .mugshotSage : .roastBrown)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.espressoBrown)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                if let actionTitle, let action {
                    Button(action: action) {
                        Text(actionTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minWidth: 44, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(
            (style == .success ? Color.mugshotMint : Color.sandBeige).opacity(0.42),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .accessibilityElement(children: .contain)
    }
}

#if DEBUG
/// Local presentation only. No list loader, authenticated session or mutation service.
struct CafeListControlsPreview: View {
    @State private var showingFriends = ProcessInfo.processInfo.arguments.contains("--ui-testing-list-friends")
    @State private var selectedFriend: String?
    private let friends = [
        SocialConnection(
            relationshipID: UUID(), userID: UUID(), displayName: "April Reed",
            username: "aprilreed", avatarURL: nil, createdAt: "", kind: "friends"
        ),
        SocialConnection(
            relationshipID: UUID(), userID: UUID(), displayName: "Samira Chamberlain Morales, Saturday coffee group",
            username: "morningvisitors", avatarURL: nil, createdAt: "", kind: "friends"
        )
    ]
    private let person = CafeListPerson(
        identityState: .visible, userID: UUID(), displayName: "Jamie Chen", username: nil, avatarURL: nil
    )

    private func sample(_ pending: Bool) -> CollaborativeCafeList {
        CollaborativeCafeList(
            id: UUID(), title: pending ? "Saturday with the neighborhood book club" : "A slow morning by the water",
            description: nil, visibility: .invited, systemKind: nil, createdAt: "", updatedAt: "",
            owner: person, accessKind: pending ? .pendingInvitation : .member,
            currentRole: pending ? "pending" : "editor", invitedRole: "editor",
            invitationStatus: pending ? "pending" : "accepted", inviter: person,
            canViewItems: !pending, canEditItems: !pending, canManage: false, canLeave: !pending,
            canDelete: false, canTransfer: false, socialActionsAvailable: true,
            cafeCount: pending ? 0 : 5, collaboratorCount: 3, pendingCount: 0,
            previewPhotoURL: nil, previewAddress: nil, items: nil, members: nil
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let selectedFriend { Text(selectedFriend) }
                CafeListInvitationCard(
                    list: sample(true), actionsDisabled: false, showsProgress: false, onDecline: {}, onAccept: {}
                )
                InlineCafeListNotice(
                    title: "Couldn’t refresh cafe lists", message: "Check your connection.", actionTitle: "Try again"
                ) {}
                CafeListMembershipSheet.sampleRow(sample(false))
                PublicCafeListsSection.sampleRow(person)
                CollaborativeCafeListTile(list: sample(false))
            }
            .padding(16)
            .frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity)
        .background(Color.creamWhite)
        .sheet(isPresented: $showingFriends) {
            CafeListFriendPicker(existingMemberIDs: [], previewFriends: friends) { friend, role in
                selectedFriend = "\(friend.username) · \(role)"
            }
            .modifier(MugshotDebugDynamicTypeModifier())
        }
    }
}
#endif
