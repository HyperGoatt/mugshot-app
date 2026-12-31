import SwiftUI

extension EnvironmentValues {
    @Entry var feedOrdersOnPage: [RemoteVisitSummary] = []
    @Entry var retryLinkedOrder: (() -> Void)? = nil
}

struct LinkedOrderButton: View {
    enum Placement { case header, actions }
    let visit: RemoteVisitSummary
    let viewerID: UUID
    let dataManager: DataManager
    let placement: Placement
    @Environment(\.feedOrdersOnPage) private var displayedVisits
    @ObservedObject private var links = LinkedOrderStore.shared
    @State private var presented = false

    var body: some View {
        let visibleIDs = links.group(for: visit.id, viewerID: viewerID)?.visitIDs ?? []
        let count = visibleIDs.count
        let previews = count > 1 ? Array(displayedVisits.lazy.filter { order in
            order.id != visit.id && visibleIDs.contains(order.id)
        }.prefix(2)) : []
        let invitations = links.invitations(for: viewerID).filter { $0.sourceVisitID == visit.id }
        Group {
            if links.isAvailable(for: viewerID), LinkedOrderEligibility.isShareable(visit.visit) {
                if placement == .header, count > 1 {
                    Button { presented = true } label: {
                        HStack(spacing: 4) {
                            if !previews.isEmpty {
                                HStack(spacing: -7) {
                                    ForEach(previews) { order in
                                        MugshotAvatar(name: order.authorDisplayName, size: 23, imageURL: order.author?.avatarURL)
                                            .overlay(Circle().stroke(Color.creamWhite, lineWidth: 1.5))
                                    }
                                }
                                .accessibilityHidden(true)
                            } else {
                                Image(systemName: "link")
                            }
                            Text("\(count) linked orders")
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityIdentifier("linkedOrders.group")
                } else if placement == .actions, visit.visit.userId == viewerID, count < 2 {
                    Button { presented = true } label: {
                        Label(invitations.isEmpty ? "Link orders" : "Manage invitations", systemImage: "link")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("linkedOrders.manage")
                } else if placement == .actions, invitations.contains(where: { $0.recipientID == viewerID }) {
                    Button { presented = true } label: {
                        Label("Review invitation", systemImage: "link").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("linkedOrders.review")
                }
            }
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.mugshotSageText)
        .sheet(isPresented: $presented) {
            LinkedOrderSheet(visit: visit, viewerID: viewerID, dataManager: dataManager)
        }
    }
}

struct LinkedOrderSheet: View {
    let visit: RemoteVisitSummary
    let viewerID: UUID
    let dataManager: DataManager
    @ObservedObject private var links = LinkedOrderStore.shared
    @EnvironmentObject private var auth: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.retryLinkedOrder) private var retryLinkedOrder
    @State private var isRecovering = false
    @State private var members: [RemoteVisitSummary] = []
    @State private var friends: [SocialConnection] = []
    @State private var candidates: [RemoteVisitSummary] = []
    @State private var selected: RemoteVisitSummary?
    @State private var editingDraft: SipDraft?
    @State private var inviting = false
    @State private var choosing = false
    @State private var leavingGroup: LinkedOrderGroup?
    @State private var withdrawing: LinkedOrderInvitation?
    @State private var loading = true
    @State private var saving = false
    @State private var failed = false
    @State private var notice: String?
    @State private var requestID = UUID()

    private var invitation: LinkedOrderInvitation? {
        links.invitations(for: viewerID).first {
            $0.recipientID == viewerID && $0.sourceVisitID == visit.id && $0.expiresAt > .now
        }
    }

    private var ownVisit: RemoteVisitSummary? {
        members.first { $0.visit.userId == viewerID }
    }

    private var sent: [LinkedOrderInvitation] {
        links.invitations(for: viewerID).filter {
            $0.senderID == viewerID && $0.sourceVisitID == ownVisit?.id
        }
    }

    private var person: String { visit.linkedOrderFirstName }

    var body: some View {
        NavigationStack {
            presentedOrders
                .alert("Unlink your order?", isPresented: Binding(
                    get: { leavingGroup != nil }, set: { if !$0 { leavingGroup = nil } }
                ), presenting: leavingGroup) { group in
                    Button("Unlink my order", role: .destructive) {
                        guard let ownVisit, group.visitIDs.contains(ownVisit.id) else { return }
                        change {
                            try await links.leave(visitID: ownVisit.id, groupID: group.id, viewerID: viewerID)
                            dismiss()
                        }
                    }
                    Button("Keep linked", role: .cancel) {}
                } message: { _ in
                    Text("Your post, ratings, replies and journal stay with you. Invitations you sent for this visit will close.")
                }
                .alert("Withdraw invitation?", isPresented: Binding(
                    get: { withdrawing != nil }, set: { if !$0 { withdrawing = nil } }
                ), presenting: withdrawing) { invite in
                    Button("Withdraw", role: .destructive) { dismissInvitation(invite) }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("Their post stays with them. They won’t be able to use this invitation.")
                }
        }
        .foregroundStyle(Color.espressoBrown)
        .tint(.mugshotSageText)
        .interactiveDismissDisabled(saving)
    }

    private var presentedOrders: some View {
        content
            .sheet(isPresented: $inviting) { invitePicker }
            .sheet(item: $selected) { order in
                if let invitation { confirmation(order, invitation: invitation) }
            }
            .fullScreenCover(item: $editingDraft, onDismiss: {
                choosing = false
                requestID = UUID()
            }) { draft in
                LogVisitView(dataManager: dataManager, preselectedCafe: draft.cafe, initialDraft: draft)
                    .interactiveDismissDisabled()
            }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 18) {
                if loading {
                    ProgressView("Checking orders…").padding(.top, 36)
                } else if failed {
                    Text("We couldn’t check these orders.").font(.headline)
                    Button("Try again") { requestID = UUID() }.buttonStyle(SecondaryButtonStyle())
                } else if auth.authenticatedUser?.id != viewerID || members.isEmpty {
                    Text("This visit is no longer available.").foregroundStyle(Color.roastBrown)
                } else {
                    if let notice {
                        Text(notice).font(.subheadline).foregroundStyle(Color.roastBrown)
                            .accessibilityIdentifier("linkedOrders.status")
                    }
                    if let invitation {
                        if isRecovering {
                            pendingLink
                        } else if choosing {
                            existingOrders(invitation)
                        } else {
                            offer(invitation)
                        }
                    } else {
                        orders
                    }
                }
            }
            .frame(maxWidth: 600)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .background(Color.creamWhite)
        .navigationTitle(choosing ? "Link an existing post" : invitation == nil ? "Linked orders" : "Invitation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(choosing ? "Back" : "Close") {
                    if choosing { choosing = false; notice = nil } else { dismiss() }
                }
            }
        }
        .disabled(saving)
        .overlay { if saving { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .task(id: requestID) { await load() }
        .onChange(of: auth.authenticatedUser?.id) { _, id in if id != viewerID { dismiss() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !saving, editingDraft == nil { requestID = UUID() }
        }
    }

    @ViewBuilder
    private var pendingLink: some View {
        Text("Finishing your order").modifier(MugshotDisplayText(size: 26))
        Text("Your sip is already in progress. Retry with the same post and photos.")
            .multilineTextAlignment(.center)
        if let retryLinkedOrder {
            Button("Finish linking this order") {
                retryLinkedOrder()
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("linkedOrders.retry")
        }
        Button("Check again") { requestID = UUID() }.frame(minHeight: 44)
    }

    /// A durable post can outlive the draft when the upload completes but the link times out.
    /// Only this recipient's exact token is protected. Ordinary Log a Sip remains independent.
    private func hasPendingUpload(_ invite: LinkedOrderInvitation) throws -> Bool {
        try PendingVisitSubmissionStore.shared.loadAll(userId: viewerID).contains { record in
            record.linkedOrderReceipt == nil &&
            record.linkedOrderIntent?.accepts(invite, now: .now) == true
        }
    }

    @ViewBuilder
    private func offer(_ invite: LinkedOrderInvitation) -> some View {
        VStack(spacing: -24) {
            LinkedOrderPhoto(visit: visit, width: 136)
            MugshotAvatar(name: visit.authorDisplayName, size: 58, imageURL: visit.author?.avatarURL)
                .overlay(Circle().stroke(Color.creamWhite, lineWidth: 3))
        }
        Text("Coffee with \(person)?").modifier(MugshotDisplayText(size: 28))
        Text("\(person) invited you to link orders at \(visit.locationTitle) on \(visit.visit.createdAtDate.formatted(date: .abbreviated, time: .omitted)).")
            .multilineTextAlignment(.center)
        Button { beginDraft(invite) } label: {
            Label("Log a Sip", systemImage: "plus").frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("linkedOrders.log")
        Button { choosing = true; requestID = UUID() } label: {
            Label("Link an existing post", systemImage: "link").frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("linkedOrders.existing")
        Text("Only friends who can see both posts see the connection. Your journal notes stay private unless you share them.")
            .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Color.roastBrown)
        Button("Decline invitation") { dismissInvitation(invite) }.frame(minHeight: 44)
    }

    @ViewBuilder
    private func existingOrders(_ invite: LinkedOrderInvitation) -> some View {
        Text("Which of your Friends posts was from this visit with \(person) at \(visit.locationTitle)?")
            .frame(maxWidth: .infinity, alignment: .leading)
        if candidates.isEmpty {
            Text("No available posts here yet. A private journal entry stays private.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
        }
        ForEach(candidates) { order in
            Button { selected = order } label: {
                LinkedOrderRow(visit: order, viewerID: viewerID, choosing: true)
            }.buttonStyle(.plain)
            Divider()
        }
        Button { beginDraft(invite) } label: {
            Label("Log a Sip", systemImage: "plus").frame(maxWidth: .infinity)
        }.buttonStyle(SecondaryButtonStyle())
    }

    private func confirmation(_ order: RemoteVisitSummary, invitation invite: LinkedOrderInvitation) -> some View {
        VStack(spacing: 18) {
            Text("Link your order?").modifier(MugshotDisplayText(size: 25))
            LinkedOrderRow(visit: order, viewerID: viewerID, choosing: true)
            Text("Join \(person) at \(visit.locationTitle). Your photos, ratings, notes and replies stay on your original post.")
                .fixedSize(horizontal: false, vertical: true)
            Button {
                selected = nil
                change {
                    if try hasPendingUpload(invite) { isRecovering = true; choosing = false; return }
                    try await links.accept(invitationID: invite.id, visitID: order.id, viewerID: viewerID)
                    notice = "Your order is linked."
                    choosing = false
                    requestID = UUID()
                }
            } label: { Text("Link my order").frame(maxWidth: .infinity) }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("linkedOrders.confirm")
            Button("Cancel") { selected = nil }.frame(minHeight: 44)
        }
        .padding(20)
        .presentationBackground(Color.creamWhite)
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var orders: some View {
        if let cafe = visit.cafe?.localCafe() {
            NavigationLink { CafeDetailView(cafe: cafe, dataManager: dataManager) } label: {
                HStack {
                    Text(visit.locationTitle).modifier(MugshotDisplayText(size: 27))
                    Image(systemName: "chevron.right").font(.footnote)
                }
            }
        }
        Text("\(visit.visit.createdAtDate.formatted(date: .abbreviated, time: .omitted)) · \(members.count == 1 ? "1 order" : "\(members.count) orders")")
            .font(.subheadline).foregroundStyle(Color.roastBrown)
        ForEach(members) { order in
            NavigationLink {
                RemoteVisitDetailView(visitId: order.id, initialSummary: order, currentUserId: viewerID, dataManager: dataManager)
            } label: { LinkedOrderRow(visit: order, viewerID: viewerID, choosing: false) }
            .buttonStyle(.plain)
            Divider()
        }
        if ownVisit != nil {
            if !sent.isEmpty {
                Text("Waiting for a reply").modifier(MugshotDisplayText(size: 21))
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(sent) { invite in
                    let friend = friends.first { $0.userID == invite.recipientID }
                    HStack {
                        Text(friend?.displayName ?? "Friend")
                        Spacer()
                        Button("Withdraw") { withdrawing = invite }.frame(minHeight: 44)
                    }
                }
            }
            Button { inviting = true } label: {
                Text(members.count == 1 && sent.isEmpty ? "Link orders" : "Invite more friends")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(PrimaryButtonStyle())
            if links.group(for: visit.id, viewerID: viewerID) != nil {
                Button("Unlink my order", role: .destructive) {
                    leavingGroup = links.group(for: visit.id, viewerID: viewerID)
                }.frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var invitePicker: some View {
        if let mine = ownVisit {
            let excluding = Set(members.map(\.visit.userId) + sent.map(\.recipientID))
            LinkedOrderPicker(viewerID: viewerID, cafeName: visit.locationTitle, excluding: excluding) { recipients, batchID in
                try await links.invite(visitID: mine.id, recipientIDs: recipients, viewerID: viewerID, operationID: batchID)
                notice = recipients.count == 1 ? "Invitation sent." : "Invitations sent."
                requestID = UUID()
            }
        }
    }


    private func beginDraft(_ invite: LinkedOrderInvitation) {
        guard auth.authenticatedUser?.id == viewerID, invite.id == invitation?.id,
              let cafe = visit.cafe?.localCafe(), cafe.remoteCafeId == visit.visit.cafeId else {
            notice = "This invitation has changed. Check the visit and try again."
            return
        }
        do {
            if try hasPendingUpload(invite) {
                choosing = false
                isRecovering = true
                return
            }
        } catch {
            failed = true
            return
        }
        if let prior = SipDraftStore.shared.readReport(in: .forUserID(viewerID)).drafts.first(where: { draft in
            guard let plan = draft.linkedOrderIntent else { return false }
            return plan.matches(draft, viewerID: viewerID) && plan.accepts(invite, now: .now)
        }) {
            editingDraft = prior
            return
        }
        var draft = SipDraft(
            ownerUserID: viewerID,
            launchContext: SipComposerLaunchContext(source: .activityInbox, preselectedCafe: cafe),
            cafe: cafe, visibility: .friends
        )
        draft.linkedOrderIntent = LinkedOrderIntent(
            draft: draft, ownerID: viewerID, action: .join(invitationID: invite.id, sourceID: visit.id, firstName: person)
        )
        editingDraft = draft
    }

    private func dismissInvitation(_ invite: LinkedOrderInvitation) {
        change {
            try await links.dismiss(invitationID: invite.id, viewerID: viewerID)
            if invite.recipientID == viewerID { dismiss() }
            else { requestID = UUID() }
        }
    }

    private func change(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !saving, auth.authenticatedUser?.id == viewerID else { return }
        saving = true
        notice = nil
        Task {
            defer { saving = false }
            do { try await operation() } catch {
                guard auth.authenticatedUser?.id == viewerID else { return }
                notice = "We couldn’t confirm that change. Check the latest orders and try again. Your post is safe."
                requestID = UUID()
            }
        }
    }

    private func load() async {
        guard auth.authenticatedUser?.id == viewerID, let cafeID = visit.visit.cafeId else { dismiss(); return }
        loading = true
        failed = false
        defer { if !Task.isCancelled { loading = false } }
        do {
            let client = try SupabaseClientProvider.shared.client()
            let service = VisitService(client: client)
            try await links.refresh(visitIDs: [visit.id], viewerID: viewerID)
            let group = links.group(for: visit.id, viewerID: viewerID)
            let ids = group?.visitIDs ?? [visit.id]
            guard ids.count > 1 || invitation != nil || visit.visit.userId == viewerID else {
                members = []
                return
            }
            var loaded: [RemoteVisitSummary] = []
            if ids.count > 1 {
                let recent = try await service.fetchVisibleCafeVisits(
                    cafeId: cafeID, currentUserId: viewerID, limit: max(24, ids.count)
                )
                let byID = Dictionary(uniqueKeysWithValues: recent.map { ($0.id, $0) })
                for id in ids {
                    try Task.checkCancellation()
                    if let summary = byID[id] { loaded.append(summary) }
                    else { loaded.append(try await service.fetchVisitDetail(visitId: id, currentUserId: viewerID).summary) }
                }
            } else {
                loaded = [visit]
            }
            loaded = loaded.filter { $0.visit.cafeId == cafeID && LinkedOrderEligibility.isShareable($0.visit) }
            if let invite = invitation {
                isRecovering = try hasPendingUpload(invite)
                if isRecovering { choosing = false }
            }
            if let invite = invitation, choosing {
                let owned = try await service.linkedOrderCandidates(cafeID: cafeID, viewerID: viewerID)
                try await links.refresh(visitIDs: owned.map(\.id), viewerID: viewerID)
                guard invitation?.id == invite.id else { throw LinkedOrderError.unavailable }
                candidates = owned.filter {
                    LinkedOrderEligibility.candidate(
                        $0.visit, for: visit.visit, viewerID: viewerID,
                        grouped: links.group(for: $0.id, viewerID: viewerID) != nil
                    )
                }.sorted {
                    abs($0.visit.createdAtDate.timeIntervalSince(visit.visit.createdAtDate)) <
                    abs($1.visit.createdAtDate.timeIntervalSince(visit.visit.createdAtDate))
                }
            }
            if loaded.contains(where: { $0.visit.userId == viewerID }) {
                friends = (try? await SocialDiscoveryService(client: client).linkedOrderFriends(viewerID: viewerID)) ?? []
            }
            try Task.checkCancellation()
            guard auth.authenticatedUser?.id == viewerID,
                  links.group(for: visit.id, viewerID: viewerID) == group else { throw LinkedOrderError.unavailable }
            members = loaded
        } catch {
            if !Task.isCancelled { failed = true; members = []; candidates = [] }
        }
    }
}

private extension RemoteVisitSummary {
    var linkedOrderFirstName: String {
        authorDisplayName.split(separator: " ").first.map(String.init) ?? authorUsername
    }
}

private struct LinkedOrderPhoto: View {
    let visit: RemoteVisitSummary
    let width: CGFloat
    var body: some View {
        let source = visit.photoURLs.first.map { MugshotPostMediaSource.remote($0) }
            ?? .placeholder(usesMugsyFallback: true, stableID: visit.id.uuidString)
        MugshotPostMediaImage(source: source)
            .frame(width: width, height: width * 4 / 3)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct LinkedOrderRow: View {
    let visit: RemoteVisitSummary
    let viewerID: UUID
    let choosing: Bool
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !size.isAccessibilitySize {
                LinkedOrderPhoto(visit: visit, width: choosing ? 76 : 96)
            }
            VStack(alignment: .leading, spacing: 6) {
                if !choosing {
                    HStack(spacing: 6) {
                        MugshotAvatar(name: visit.authorDisplayName, size: 24, imageURL: visit.author?.avatarURL)
                        Text(visit.visit.userId == viewerID ? "You" : visit.authorDisplayName)
                            .font(.subheadline.weight(.semibold))
                    }
                } else {
                    Text(visit.visit.createdAtDate.formatted(date: .abbreviated, time: .shortened))
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                }
                Text(visit.visit.drinkDisplayName).modifier(MugshotDisplayText(size: 21))
                SipCardRatingsView(summary: visit) { scores in
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        rating("Sip", score: scores.sip)
                        if let cafe = scores.cafe { rating("Cafe", score: cafe) }
                    }
                }
                if let caption = visit.visit.caption.remoteTrimmedNonEmpty {
                    Text(caption).font(.subheadline).lineLimit(3)
                }
                if !choosing {
                    let count = visit.socialState.commentCount
                    Label(count == 0 ? "Reply" : count == 1 ? "1 reply" : "\(count) replies", systemImage: "bubble.left")
                        .font(.footnote).foregroundStyle(Color.mugshotSageText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(Color.espressoBrown)
        .contentShape(Rectangle())
    }

    private func rating(_ title: String, score: Double) -> some View {
        HStack(spacing: 3) {
            Text(title)
            Image(systemName: "star.fill").imageScale(.small).accessibilityHidden(true)
            Text(score, format: .number.precision(.fractionLength(1))).fontWeight(.semibold)
        }
        .font(.footnote)
        .foregroundStyle(title == "Sip" ? Color.roastBrown : Color.mugshotSageText)
        .accessibilityElement(children: .combine)
    }
}

struct LinkedOrderPicker: View {
    let viewerID: UUID
    let cafeName: String
    let excluding: Set<UUID>
    let choosingForDraft: Bool
    let submit: ([UUID], UUID) async throws -> Void
    @EnvironmentObject private var auth: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var batchID = UUID()
    @State private var selected: Set<UUID>
    @State private var friends: [SocialConnection] = []
    @State private var query = ""
    @State private var saving = false
    @State private var loading = true
    @State private var failed = false
    @State private var error: String?

    init(viewerID: UUID, cafeName: String, excluding: Set<UUID> = [], selection: [UUID]? = nil,
         submit: @escaping ([UUID], UUID) async throws -> Void) {
        self.viewerID = viewerID
        self.cafeName = cafeName
        self.excluding = excluding
        choosingForDraft = selection != nil
        self.submit = submit
        _selected = State(initialValue: Set(selection ?? []))
    }

    private var buttonTitle: String {
        if choosingForDraft {
            if selected.isEmpty { return "Done" }
            return selected.count == 1 ? "Add 1 friend" : "Add \(selected.count) friends"
        }
        return selected.count == 1 ? "Send 1 invitation" : "Send \(selected.count) invitations"
    }

    private var matches: [SocialConnection] {
        friends.filter {
            query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query)
                || $0.username.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text("Invite friends from \(cafeName). Each friend decides whether to join.")
                        .foregroundStyle(Color.roastBrown)
                    if loading {
                        ProgressView("Loading friends…")
                    } else if failed {
                        Button("Try loading friends again") { Task { await load() } }
                    } else if matches.isEmpty {
                        Text(friends.isEmpty ? "No more friends to invite here." : "No matching friends.")
                    } else {
                        ForEach(matches) { friend in
                            MugshotPersonChoice(
                                displayName: friend.displayName, username: friend.username, avatarURL: friend.avatarURL,
                                isSelected: selected.contains(friend.userID)
                            ) {
                                error = nil
                                if selected.contains(friend.userID) { selected.remove(friend.userID) }
                                else if selected.count < 100 { selected.insert(friend.userID) }
                                else { error = "Invite up to 100 friends at a time." }
                            }
                            Divider()
                        }
                    }
                }
                .padding(18)
            }
            .background(Color.creamWhite)
            .safeAreaInset(edge: .bottom) {
                VStack {
                    Text(error ?? (choosingForDraft ? "Invitations go out after your sip is posted." :
                                    "Only the friends you select get an invitation."))
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    Button {
                        saving = true
                        Task {
                            defer { saving = false }
                            guard auth.authenticatedUser?.id == viewerID else { dismiss(); return }
                            do { try await submit(Array(selected), batchID); dismiss() }
                            catch { self.error = "We couldn’t confirm the invitations. Try again." }
                        }
                    } label: {
                        Text(buttonTitle)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(loading || failed || (!choosingForDraft && selected.isEmpty))
                    .accessibilityIdentifier("linkedOrders.send")
                }
                .padding().background(Color.creamWhite)
            }
            .onChange(of: selected) { _, _ in batchID = UUID() }
            .searchable(text: $query, prompt: "Search friends")
            .navigationTitle("Who was there?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { await load() }
            .onChange(of: auth.authenticatedUser?.id) { _, id in if id != viewerID { dismiss() } }
            .disabled(saving)
        }
        .tint(.mugshotSageText)
        .foregroundStyle(Color.espressoBrown)
        .interactiveDismissDisabled(saving)
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        do {
            let people = try await SocialDiscoveryService(client: SupabaseClientProvider.shared.client())
                .linkedOrderFriends(viewerID: viewerID)
            guard !Task.isCancelled, auth.authenticatedUser?.id == viewerID else { return }
            friends = people.filter { $0.userID != viewerID && !excluding.contains($0.userID) }
            selected.formIntersection(friends.map(\.userID))
        } catch { failed = true }
    }
}
