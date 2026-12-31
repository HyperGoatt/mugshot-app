//
//  FeedTabView.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI
import UIKit

enum FeedPostRoute: Identifiable, Hashable {
    case local(Visit)
    case remote(RemoteVisitSummary)

    var visitID: UUID {
        switch self {
        case .local(let visit): return visit.id
        case .remote(let visit): return visit.id
        }
    }

    var id: String {
        switch self {
        case .local: return "local:\(visitID.uuidString)"
        case .remote: return "remote:\(visitID.uuidString)"
        }
    }

    static func == (lhs: FeedPostRoute, rhs: FeedPostRoute) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// Helper view to display the poster image for a visit
struct PosterImageView: View {
    let visit: Visit
    
    var body: some View {
        if let posterPath = visit.posterImagePath {
            PhotoImageView(photoPath: posterPath)
        } else {
            RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous)
                .fill(Color.sandBeige.opacity(0.72))
                .overlay(
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(.roastBrown.opacity(0.42))
                )
        }
    }
}

@MainActor
final class RemoteFeedMemoryCache {
    struct Entry {
        let visits: [RemoteVisitSummary]
        let hasMore: Bool
        let updatedAt: Date

        var isFresh: Bool { Date().timeIntervalSince(updatedAt) < 60 }
    }

    static let shared = RemoteFeedMemoryCache()
    private var entries: [String: Entry] = [:]

    func clear() { entries.removeAll() }

    func entry(for key: String) -> Entry? { entries[key] }

    /// Patch only matching visits already in this viewer’s cached scopes.
    /// Reactions cannot copy a page from a different scope or renew its age.
    func updateSocialState(_ state: RemoteVisitSocialState, visitID: UUID, viewerID: UUID) {
        for key in entries.keys where key.hasPrefix(viewerID.uuidString + "-") {
            guard let entry = entries[key],
                  let index = entry.visits.firstIndex(where: { $0.id == visitID }) else { continue }
            var visits = entry.visits
            visits[index] = visits[index].updatingSocialState(state)
            entries[key] = Entry(visits: visits, hasMore: entry.hasMore, updatedAt: entry.updatedAt)
        }
    }

    func store(_ visits: [RemoteVisitSummary], hasMore: Bool, for key: String) {
        entries[key] = Entry(visits: visits, hasMore: hasMore, updatedAt: Date())
    }
}

enum FeedViewport {
    static let dockHeight: CGFloat = 91
    static func postHeight(in availableHeight: CGFloat) -> CGFloat {
        // Keep the whole post on screen in portrait. In landscape or while
        // editing a search, scrolling takes precedence over clipping text.
        max(320, availableHeight - dockHeight)
    }
}

struct FeedTabView: View {
    @ObservedObject var dataManager: DataManager
    @ObservedObject var activityStore: ActivityCenterStore
    var scrollToTopRequest = 0
    var onLogVisitRequested: ((Cafe) -> Void)? = nil
    var onComposeDraft: ((SipDraft) -> Void)? = nil
    var onActivityRequested: (() -> Void)? = nil
    @EnvironmentObject private var authModel: AppAuthModel
    @EnvironmentObject private var tabCoordinator: TabCoordinator
    @StateObject private var locationManager = LocationManager()
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @Environment(\.dynamicTypeSize) private var textSize

    private var reducesMotion: Bool { motionOverride ?? reduceMotion }
    @State private var selectedScope: FeedScope = .friends
    @ObservedObject private var linkedOrders = LinkedOrderStore.shared
    @State private var journalSide: SipDetailJournalSide?
    @State private var sending: RemoteVisitSummary?
    @State private var selectedPostRoute: FeedPostRoute?
    @State private var selectedProfileRoute: PeopleProfileRoute?
    @State private var selectedCafeRoute: CanonicalCafeRoute?
    @State private var selectedPostPhotoKey: String?
    @State private var remoteVisits: [RemoteVisitSummary] = []
    @State private var mediaSelections = FeedMediaSelectionStore()
    @State private var canonicalSipCount = 0
    @State private var isLoadingRemoteVisits = false
    @State private var loadedFeedKey: String?
    @State private var activePageRequestID: UUID?
    @State private var pendingFavoriteCafeIDs: Set<UUID> = []
    @State private var hasMoreRemoteVisits = false
    @State private var remoteVisitError: String?
    @State private var pendingSocialVisitIDs: Set<UUID> = []
    @State private var socialRecoveryMessage: String?
    @State private var activeFeedRequestID: UUID?
    @State private var feedSearchQuery = ""
    @State private var isFeedSearchPresented = false
    @State private var isPeopleHubPresented = false
    @State private var peopleHubSource: PeopleDiscoverySource = .feed
    @State private var showsPeopleFirstWeekPrompt = false
    @State private var opensComments = false
    @State private var reactionsFor: RemoteVisitSummary?
    @AppStorage(RoadmapFeatureFlags.phase3ExplainableTasteGraph) private var phase3ExplainableTasteGraph = true
    @FocusState private var isFeedSearchFocused: Bool

    private let feedPageSize = 12
    private enum ScrollAnchor {
        static let top = "feed.top"
    }

    private var feedTaskID: String {
        "\(authModel.authenticatedUser?.id.uuidString ?? "signed-out")-\(selectedScope.displayName)-\(dataManager.journalRevision)"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if tabIsActive {
                    feedHeader
                } else {
                    feedHeader.hidden()
                }
                if isFeedSearchPresented {
                    feedSearchBar
                        .accessibilityHidden(!tabIsActive)
                        .transition(reducesMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
                GeometryReader { viewport in
                    feedStream
                        .environment(\.feedPostHeight, FeedViewport.postHeight(
                            in: viewport.size.height
                        ))
                        .ignoresSafeArea(.container, edges: .bottom)
                }
            }
            .background(Color.creamWhite)
            .navigationDestination(item: $selectedPostRoute) { route in
                Group {
                    switch route {
                    case .local(let visit):
                        VisitDetailView(
                            visit: visit,
                            dataManager: dataManager,
                            initialPhotoCacheKey: selectedPostPhotoKey,
                            opensComments: opensComments,
                            initialJournalSide: journalSide,
                            fromFeed: true
                        )
                    case .remote(let visit):
                        RemoteVisitDetailView(
                            visitId: visit.id,
                            initialSummary: visit,
                            currentUserId: authModel.authenticatedUser?.id,
                            dataManager: dataManager,
                            initialPhotoCacheKey: selectedPostPhotoKey,
                            opensComments: opensComments,
                            initialJournalSide: journalSide,
                            fromFeed: true,
                            onComposeDraft: { draft in
                                selectedPostRoute = nil
                                onComposeDraft?(draft)
                            },
                            onSocialStateChanged: { updateRemoteVisit(id: visit.id, socialState: $0) }
                        )
                    }
                }
                .id(route.id)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("feed.destination.\(route.visitID.uuidString)")
            }
            .navigationDestination(item: $selectedProfileRoute) { route in
                PublicProfileView(
                    route: route,
                    dataManager: dataManager,
                    onRelationshipChanged: {
                        await loadRemoteFeedIfNeeded(forceRefresh: true)
                    }
                )
            }
        }
        .sheet(item: $sending) { post in
            RecommendToFriendView(
                kind: post.visit.recipeVersionID == nil ? .visit : .recipe,
                targetID: post.visit.recipeVersionID ?? post.id,
                title: post.visit.drinkDisplayName
            )
        }
        .sheet(item: $reactionsFor) { summary in
            ReactionPeopleView(visitID: summary.id, dataManager: dataManager)
        }
        .sheet(isPresented: $isPeopleHubPresented) {
            PeopleDiscoveryHubView(
                dataManager: dataManager,
                source: peopleHubSource
            )
        }
        .sheet(item: $selectedCafeRoute) { route in
            if let cafe = route.cafe {
                CafeDetailView(cafe: cafe, dataManager: dataManager, initialDetent: .medium)
                    .environmentObject(authModel)
            } else {
                CanonicalCafeUnavailableView(cafeID: route.cafeID)
            }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, _ in
            mediaSelections = FeedMediaSelectionStore()
            reactionsFor = nil
            selectedPostRoute = nil
            sending = nil
            linkedOrders.reset()
            pendingSocialVisitIDs.removeAll()
            pendingFavoriteCafeIDs.removeAll()
            socialRecoveryMessage = nil
        }
        .environment(\.feedMediaSelections, mediaSelections)
        .environment(\.feedOrdersOnPage, remoteVisits)
        .task(id: "\(feedTaskID)|\(tabIsActive)") {
            guard tabIsActive else { return }
            await loadRemoteFeedIfNeeded()
            await refreshPeoplePromptEligibility()
        }
    }

    private var feedStream: some View {
        ScrollViewReader { scrollProxy in
            MugshotPullRefreshScrollView(
                indicatorTopInset: 0,
                refreshIdentity: feedTaskID,
                isActive: tabIsActive,
                refresh: { await loadRemoteFeedIfNeeded(forceRefresh: true) }
            ) { refreshReservation in
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: refreshReservation)
                        .id(ScrollAnchor.top)
                        .accessibilityHidden(true)
                    feedContent
                }
                .frame(maxWidth: 668)
                .frame(maxWidth: .infinity)
                .padding(.bottom, FeedViewport.dockHeight + DesignSystem.Space.sm)
                .accessibilityElement(children: tabIsActive ? .contain : .ignore)
                .accessibilityHidden(!tabIsActive)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.creamWhite)
            .onChange(of: selectedScope) { _, _ in
                scrollProxy.scrollTo(ScrollAnchor.top, anchor: .top)
            }
            .task(id: scrollToTopRequest) {
                guard scrollToTopRequest > 0 else { return }
                await Task.yield()
                withAnimation(reducesMotion ? nil : DesignSystem.Motion.base) {
                    scrollProxy.scrollTo(ScrollAnchor.top, anchor: .top)
                }
            }
        }
    }

    private var pendingInvitations: Int {
        guard let viewer = authModel.authenticatedUser?.id else { return 0 }
        return linkedOrders.invitations(for: viewer).filter { $0.recipientID == viewer }.count
    }

    private var feedHeader: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("Show sips from", selection: $selectedScope) {
                    ForEach([FeedScope.friends, .ranked, .everyone], id: \.self) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                Divider()
                Button {
                    peopleHubSource = .feed
                    isPeopleHubPresented = true
                } label: { Label("Friends and requests", systemImage: "person.2") }
                Text(MugshotCount.sips(canonicalSipCount) + " in your Journal")
            } label: {
                HStack(spacing: 7) {
                    Text(selectedScope.displayName)
                        .font(.system(.title, design: .serif))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.roastBrown)
                }
                .foregroundStyle(Color.espressoBrown)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(selectedScope.displayName)
            .accessibilityHint("Switch feeds or find friends")
            .accessibilityIdentifier("mugshot.screen.title.feed")
            Spacer(minLength: 4)
            Button {
                withAnimation(reducesMotion ? nil : DesignSystem.Motion.fast) {
                    isFeedSearchPresented.toggle()
                }
                if isFeedSearchPresented {
                    Task { @MainActor in
                        await Task.yield()
                        guard isFeedSearchPresented, tabIsActive else { return }
                        isFeedSearchFocused = true
                    }
                } else { feedSearchQuery = "" }
            } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 20))
                    .foregroundStyle(isFeedSearchPresented ? Color.mugshotSageText : .espressoBrown)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Search feed")
            Button { onActivityRequested?() } label: {
                Image(systemName: "bell").font(.system(size: 20))
                    .foregroundStyle(Color.espressoBrown)
                    .overlay(alignment: .topTrailing) {
                        if pendingInvitations > 0 || activityStore.hasUnread {
                            Circle().fill(Color.mugshotSageText)
                                .overlay(Circle().strokeBorder(Color.creamWhite, lineWidth: 2))
                                .frame(width: 11, height: 11).offset(x: 4, y: -3)
                        }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Activity")
            .accessibilityValue("\(activityStore.inboxUnreadCount) unread, \(pendingInvitations) order invitations")
        }
        .buttonStyle(.plain)
        .padding(.leading, 18).padding(.trailing, 8)
        .frame(maxWidth: 668, minHeight: 46)
    }

    private var peopleFirstWeekPrompt: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.2.badge.plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.mugshotSage)
                .frame(width: 34, height: 34)
                .background(Color.foamWhite, in: Circle())

            VStack(alignment: .leading, spacing: 5) {
                Text("Coffee is better with friends")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.espressoBrown)
                Text("Choose a contact, share your profile, or search by @username.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.secondaryText)
                Button {
                    peopleHubSource = .firstWeek
                    isPeopleHubPresented = true
                    consumePeoplePrompt("opened")
                } label: {
                    Text("Find your people")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            Spacer(minLength: 4)
            Button {
                consumePeoplePrompt("dismissed")
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss find friends prompt")
        }
        .padding(14)
        .background(Color.mugshotMint.opacity(0.24))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
    }

    @MainActor
    private func refreshPeoplePromptEligibility() async {
        guard authModel.authenticatedUser != nil,
              let client = try? SupabaseClientProvider.shared.client(),
              let eligible = try? await PeopleDiscoveryService(client: client).firstWeekPromptEligible(),
              eligible else {
            showsPeopleFirstWeekPrompt = false
            return
        }
        guard !showsPeopleFirstWeekPrompt else { return }
        showsPeopleFirstWeekPrompt = true
        MugshotAnalytics.shared.capture(.peopleFirstWeekPrompt(action: "viewed"))
        try? await PeopleDiscoveryService(
            client: SupabaseClientProvider.shared.client()
        ).consumeFirstWeekPrompt(outcome: "shown")
    }

    private func consumePeoplePrompt(_ outcome: String) {
        showsPeopleFirstWeekPrompt = false
        MugshotAnalytics.shared.capture(.peopleFirstWeekPrompt(action: outcome))
        Task {
            guard let client = try? SupabaseClientProvider.shared.client() else { return }
            try? await PeopleDiscoveryService(client: client).consumeFirstWeekPrompt(outcome: outcome)
        }
    }
    
    private var visits: [Visit] {
        guard let currentUserId = dataManager.appData.currentUser?.id else {
            return []
        }
        return dataManager.getFeedVisits(scope: selectedScope, currentUserId: currentUserId)
    }

    private var feedSearchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17))
                .foregroundStyle(Color.roastBrown)
                .accessibilityHidden(true)

            TextField("Search drinks, cafes, captions, or people", text: $feedSearchQuery)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isFeedSearchFocused)
                .accessibilityLabel("Search sips")
                .frame(minHeight: 44)

            if !feedSearchQuery.isEmpty {
                Button {
                    feedSearchQuery = ""
                    isFeedSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.roastBrown)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear feed search")
            }

            Button {
                feedSearchQuery = ""
                isFeedSearchFocused = false
                withAnimation(reducesMotion ? nil : DesignSystem.Motion.fast) {
                    isFeedSearchPresented = false
                }
            } label: {
                Group {
                    if textSize.isAccessibilitySize {
                        Image(systemName: "xmark").font(.system(size: 18, weight: .bold))
                    } else {
                        Text("Cancel").font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(Color.mugshotSageText)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel")
        }
        .padding(.horizontal, 12)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.Radius.control)
                .stroke(Color.mugshotLine)
        }
        .frame(maxWidth: 636)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var feedContent: some View {
        if authModel.authenticatedUser != nil {
            remoteFeedContent
        } else {
            localFeedContent
        }
    }

    private func openPost(_ route: FeedPostRoute, photoKey: String? = nil, comments: Bool = false,
                          journal: SipDetailJournalSide? = nil) {
        journalSide = journal
        selectedPostPhotoKey = photoKey
        opensComments = comments
        selectedPostRoute = route
    }

    @ViewBuilder
    private var remoteFeedContent: some View {
        if loadedFeedKey != feedTaskID || isLoadingRemoteVisits {
            MugshotLoadingState(layout: .feed, count: 3, label: "Loading your feed")
                .padding(.horizontal, 16)
        } else if let remoteVisitError {
            MugshotRecoveryCard(
                title: "Couldn’t load your feed",
                message: remoteVisitError,
                actionTitle: "Retry"
            ) {
                Task { await loadRemoteFeedIfNeeded() }
            }
            .padding(16)
        } else if remoteVisits.isEmpty {
            MugsyEmptyStateView(
                placement: selectedScope == .friends ? .friendsEmpty : .feedEmpty,
                title: selectedScope == .friends ? "Who do you get coffee with?" : "No public visits yet",
                message: selectedScope == .friends ? "Add a friend to see what they’re drinking." : "Public sips will appear here as people log them.",
                primaryAction: logSipEmptyAction,
                secondaryAction: selectedScope == .friends ? findPeopleEmptyAction : exploreMapEmptyAction
            )
            .padding(.horizontal, 16)
        } else if filteredRemoteVisits.isEmpty {
            MugsyEmptyStateView(
                placement: .feedFiltered,
                title: "No matching sips",
                message: "Try another drink, cafe, caption, or username.",
                primaryAction: clearSearchEmptyAction,
                secondaryAction: exploreMapEmptyAction
            )
            .padding(.horizontal, 16)
        } else {
            ForEach(Array(filteredRemoteVisits.enumerated()), id: \.element.id) { index, visit in
                RemoteFeedVisitCard(
                    visit: visit,
                    isCafeSaved: isCafeSaved(for: visit),
                    isSocialActionInFlight: pendingSocialVisitIDs.contains(visit.id),
                    isSavingCafe: visit.cafe.map { pendingFavoriteCafeIDs.contains($0.id) } ?? false,
                    showsRecommendationReason: phase3ExplainableTasteGraph && selectedScope == .ranked,
                    onOpen: {
                        openPost(.remote(visit))
                    },
                    onAuthorTap: {
                        openAuthorProfile(for: visit)
                    },
                    onMediaOpen: { key in
                        openPost(.remote(visit), photoKey: key)
                    },
                    onCafeTap: {
                        guard visit.visit.journalContext == .cafe,
                              let cafeID = visit.visit.cafeId else { return }
                        selectedCafeRoute = CanonicalCafeRoute(
                            cafeID: cafeID,
                            cafe: visit.cafe?.localCafe()
                        )
                    },
                    onLike: {
                        toggleRemoteLike(for: visit)
                    },
                    onReaction: { reaction in
                        setRemoteReaction(for: visit, reaction: reaction)
                    },
                    onSaveCafe: {
                        saveCafe(from: visit)
                    },
                    onComment: {
                        openPost(.remote(visit), comments: true)
                    },
                    onLikers: { reactionsFor = visit },
                    viewerID: authModel.authenticatedUser?.id,
                    links: authModel.authenticatedUser.map { SipPostLinks(visit: visit, viewerID: $0.id, dataManager: dataManager) },
                    onJournal: { side, key in openPost(.remote(visit), photoKey: key, journal: side) },
                    onSend: { sending = visit }
                )
                if index == 0, showsPeopleFirstWeekPrompt {
                    peopleFirstWeekPrompt.padding(16)
                }
            }

            if hasMoreRemoteVisits && feedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading more sips…")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .task(id: remoteVisits.last?.id) {
                    await loadNextRemoteFeedPage()
                }
            }

            if let socialRecoveryMessage {
                Text(socialRecoveryMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.sandBeige.opacity(0.58))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private var localFeedContent: some View {
        if visits.isEmpty {
            MugsyEmptyStateView(
                placement: .feedEmpty,
                title: "Your feed starts with a sip",
                message: "Log a cafe or Home sip and your memories will begin gathering here.",
                primaryAction: logSipEmptyAction,
                secondaryAction: exploreMapEmptyAction
            )
            .padding(.horizontal, 16)
        } else if filteredLocalVisits.isEmpty {
            MugsyEmptyStateView(
                placement: .feedFiltered,
                title: "No matching sips",
                message: "Try another drink, cafe, or note.",
                primaryAction: clearSearchEmptyAction,
                secondaryAction: exploreMapEmptyAction
            )
            .padding(.horizontal, 16)
        } else {
            ForEach(filteredLocalVisits) { visit in
                VisitCard(
                    visit: visit,
                    dataManager: dataManager,
                    onOpen: {
                        openPost(.local(visit))
                    },
                    onMediaOpen: { key in
                        openPost(.local(visit), photoKey: key)
                    },
                    onCafeTap: {
                        guard visit.context == .cafe else { return }
                        selectedCafeRoute = CanonicalCafeRoute(
                            cafeID: visit.cafeId,
                            cafe: dataManager.getCafe(id: visit.cafeId)
                        )
                    },
                    onComment: { openPost(.local(visit), comments: true) },
                    onJournal: { side, key in openPost(.local(visit), photoKey: key, journal: side) }
                )
            }
        }
    }

    private var filteredRemoteVisits: [RemoteVisitSummary] {
        let matches = remoteVisits.filter { $0.matchesFeedSearch(feedSearchQuery) }
        guard selectedScope == .friends, let viewerID = authModel.authenticatedUser?.id else { return matches }
        let keep = linkedOrders.visibleRepresentatives(matches.map(\.id), viewerID: viewerID)
        return matches.filter { keep.contains($0.id) }
    }

    private var filteredLocalVisits: [Visit] {
        let query = feedSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return visits }

        return visits.filter { visit in
            let cafeName = dataManager.getCafe(id: visit.cafeId)?.name ?? ""
            let searchableText = [visit.journalDrinkName, visit.caption, cafeName]
                .joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let tokens = query
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .split(whereSeparator: \.isWhitespace)
            return tokens.allSatisfy { searchableText.contains(String($0)) }
        }
    }

    private var logSipEmptyAction: MugsyEmptyStateAction {
        MugsyEmptyStateAction(
            "Log a Sip",
            systemImage: "plus.circle.fill",
            accessibilityHint: "Opens the guided sip composer"
        ) {
            withAnimation(DesignSystem.Motion.base) {
                tabCoordinator.selectedTab = .add
            }
        }
    }

    private var exploreMapEmptyAction: MugsyEmptyStateAction {
        MugsyEmptyStateAction(
            "Explore Map",
            systemImage: "map.fill",
            accessibilityHint: "Switches to Map to discover cafes"
        ) {
            withAnimation(DesignSystem.Motion.base) {
                tabCoordinator.selectedTab = .map
            }
        }
    }

    private var findPeopleEmptyAction: MugsyEmptyStateAction {
        MugsyEmptyStateAction(
            "Find people",
            systemImage: "person.2.fill",
            accessibilityHint: "Opens people search and friend requests"
        ) {
            peopleHubSource = .friendsEmpty
            isPeopleHubPresented = true
        }
    }

    private var clearSearchEmptyAction: MugsyEmptyStateAction {
        MugsyEmptyStateAction(
            "Clear search",
            systemImage: "xmark.circle.fill",
            accessibilityHint: "Clears the search and shows all available sips"
        ) {
            feedSearchQuery = ""
            isFeedSearchFocused = false
        }
    }

    @discardableResult
    private func loadRemoteFeedIfNeeded(forceRefresh: Bool = false) async -> MugshotRefreshOutcome {
        guard let userId = authModel.authenticatedUser?.id else {
            remoteVisits = []
            loadedFeedKey = nil
            activeFeedRequestID = nil
            activePageRequestID = nil
            canonicalSipCount = dataManager.appData.visits.count
            remoteVisitError = nil
            isLoadingRemoteVisits = false
            return .cancelled
        }

        let scope = selectedScope
        let cacheKey = feedTaskID
        let requestID = UUID()
        activeFeedRequestID = requestID
        remoteVisitError = nil
        if loadedFeedKey != cacheKey {
            loadedFeedKey = cacheKey
            remoteVisits = []
            activePageRequestID = nil
            hasMoreRemoteVisits = false
            socialRecoveryMessage = nil
        }
        if !forceRefresh, let cached = RemoteFeedMemoryCache.shared.entry(for: cacheKey) {
            remoteVisits = cached.visits
            hasMoreRemoteVisits = cached.hasMore
            isLoadingRemoteVisits = false
            if cached.isFresh {
                try? await linkedOrders.refresh(visitIDs: cached.visits.map(\.id), viewerID: userId)
                return .success
            }
        }

        isLoadingRemoteVisits = remoteVisits.isEmpty
        defer {
            // Cancellation must release this request's loading state while a
            // newer scope/refresh keeps ownership of its own pending state.
            if activeFeedRequestID == requestID { isLoadingRemoteVisits = false }
        }

        do {
            let client = try SupabaseClientProvider.shared.client()
            let service = VisitService(client: client)
            let visits = try await PerformanceMonitor.measure("Feed initial page") {
                try await service.fetchFeedVisits(
                    scope: scope,
                    currentUserId: userId,
                    limit: feedPageSize,
                    location: locationManager.location
                )
            }
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userId, feedTaskID == cacheKey, activeFeedRequestID == requestID else { return .cancelled }
            remoteVisits = visits
            hasMoreRemoteVisits = visits.count == feedPageSize
            RemoteFeedMemoryCache.shared.store(visits, hasMore: hasMoreRemoteVisits, for: cacheKey)
            isLoadingRemoteVisits = false
            try? await linkedOrders.refresh(visitIDs: visits.map(\.id), viewerID: userId)
            await refreshCanonicalSipCount(userID: userId, service: service)
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userId,
                  feedTaskID == cacheKey, activeFeedRequestID == requestID else { return .cancelled }
            return .success
        } catch {
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userId, feedTaskID == cacheKey, activeFeedRequestID == requestID else { return .cancelled }
            let message = MugshotUserFacingError.message(for: error, context: .loading)
            if remoteVisits.isEmpty {
                remoteVisitError = message
            } else {
                socialRecoveryMessage = "Couldn’t refresh just now. Your recent feed is still here."
            }
            return .failure
        }
    }

    @MainActor
    private func refreshCanonicalSipCount(
        userID: UUID,
        service: VisitService? = nil
    ) async {
        do {
            let resolvedService: VisitService
            if let service {
                resolvedService = service
            } else {
                resolvedService = VisitService(client: try SupabaseClientProvider.shared.client())
            }
            canonicalSipCount = try await resolvedService.fetchOwnerSipCount(userId: userID)
        } catch {
            // A count failure should never replace an otherwise healthy feed.
            canonicalSipCount = max(canonicalSipCount, dataManager.appData.visits.count)
        }
    }

    private func loadNextRemoteFeedPage() async {
        guard activePageRequestID == nil,
              loadedFeedKey == feedTaskID,
              hasMoreRemoteVisits,
              let userId = authModel.authenticatedUser?.id,
              let lastVisit = remoteVisits.last else {
            return
        }

        let scope = selectedScope
        let cacheKey = feedTaskID
        let pageID = UUID()
        activePageRequestID = pageID
        defer { if activePageRequestID == pageID { activePageRequestID = nil } }

        do {
            let client = try SupabaseClientProvider.shared.client()
            let nextPage = try await PerformanceMonitor.measure("Feed next page") {
                try await VisitService(client: client).fetchFeedVisits(
                    scope: scope,
                    currentUserId: userId,
                    limit: feedPageSize,
                    before: RemoteFeedCursor(lastVisit),
                    location: locationManager.location
                )
            }
            guard !Task.isCancelled, activePageRequestID == pageID,
                  cacheKey == feedTaskID, remoteVisits.last?.id == lastVisit.id else { return }

            let existingIDs = Set(remoteVisits.map(\.id))
            let uniquePage = nextPage.filter { !existingIDs.contains($0.id) }
            remoteVisits.append(contentsOf: uniquePage)
            hasMoreRemoteVisits = nextPage.count == feedPageSize && !uniquePage.isEmpty
            RemoteFeedMemoryCache.shared.store(
                remoteVisits,
                hasMore: hasMoreRemoteVisits,
                for: cacheKey
            )
            try? await linkedOrders.refresh(visitIDs: uniquePage.map(\.id), viewerID: userId)
        } catch {
            guard !Task.isCancelled, activePageRequestID == pageID, cacheKey == feedTaskID else { return }
            socialRecoveryMessage = "Couldn’t load more sips. Pull to refresh and try again."
        }
    }

    private func isCafeSaved(for visit: RemoteVisitSummary) -> Bool {
        guard let remoteCafeId = visit.cafe?.id else {
            return false
        }

        return dataManager.appData.cafes.contains { cafe in
            (cafe.remoteCafeId == remoteCafeId || cafe.id == remoteCafeId) && cafe.isFavorite
        }
    }

    private func toggleRemoteLike(for visit: RemoteVisitSummary) {
        setRemoteReaction(
            for: visit,
            reaction: visit.socialState.viewerReaction == nil ? .like : nil
        )
    }

    private func setRemoteReaction(
        for visit: RemoteVisitSummary,
        reaction: PostReactionKind?
    ) {
        guard let userId = authModel.authenticatedUser?.id else {
            return
        }

        guard pendingSocialVisitIDs.insert(visit.id).inserted else { return }
        socialRecoveryMessage = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let optimisticReactionState = visit.socialState.reactionState
            .replacingViewerReaction(with: reaction)
        updateRemoteVisit(
            id: visit.id,
            socialState: RemoteVisitSocialState(
                likeCount: optimisticReactionState.totalCount,
                commentCount: visit.socialState.commentCount,
                currentUserHasLiked: reaction != nil,
                reactionState: optimisticReactionState
            )
        )

        Task {
            do {
                let client = try SupabaseClientProvider.shared.client()
                let service = VisitService(client: client)
                let reactionState = try await service.setReaction(
                    visitId: visit.id,
                    userId: userId,
                    reaction: reaction
                )
                guard authModel.authenticatedUser?.id == userId else { return }
                let state = RemoteVisitSocialState(
                    likeCount: reactionState.totalCount,
                    commentCount: visit.socialState.commentCount,
                    currentUserHasLiked: reactionState.viewerReaction != nil,
                    reactionState: reactionState
                )
                updateRemoteVisit(id: visit.id, socialState: state)
                MugshotAnalytics.shared.capture(
                    .sipLiked(
                        action: reaction == nil ? .removed : .added,
                        surface: .feed
                    )
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                guard authModel.authenticatedUser?.id == userId else { return }
                updateRemoteVisit(id: visit.id, socialState: visit.socialState)
                socialRecoveryMessage = MugshotUserFacingError.message(for: error, context: .social)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            pendingSocialVisitIDs.remove(visit.id)
        }
    }

    private func openAuthorProfile(for visit: RemoteVisitSummary) {
        guard let author = visit.author else {
            openPost(.remote(visit))
            return
        }
        selectedProfileRoute = PeopleProfileRoute(
            id: author.id,
            displayName: visit.authorDisplayName,
            username: visit.authorUsername
        )
    }

    private func saveCafe(from visit: RemoteVisitSummary) {
        guard let remoteCafe = visit.cafe,
              let userId = authModel.authenticatedUser?.id,
              pendingFavoriteCafeIDs.insert(remoteCafe.id).inserted else { return }

        let existing = existingCafeState(for: remoteCafe.id)
        let isFavorite = !existing.isFavorite
        let localCafe = dataManager.upsertRemoteCafe(
            remoteCafe, isFavorite: isFavorite, wantToTry: existing.wantToTry
        )
        socialRecoveryMessage = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        Task {
            defer { pendingFavoriteCafeIDs.remove(remoteCafe.id) }
            do {
                let client = try SupabaseClientProvider.shared.client()
                let summary = try await CafeStateService(client: client).setCafeState(
                    userId: userId, cafe: localCafe, isFavorite: isFavorite, wantToTry: existing.wantToTry
                )
                guard authModel.authenticatedUser?.id == userId else { return }
                dataManager.applyRemoteCafeState(summary)
                MugshotAnalytics.shared.capture(
                    .cafeStateChanged(state: .favorite, action: isFavorite ? .added : .removed, surface: .feed)
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                guard authModel.authenticatedUser?.id == userId else { return }
                dataManager.setCafeState(
                    cafeId: localCafe.id, isFavorite: existing.isFavorite, wantToTry: existing.wantToTry
                )
                socialRecoveryMessage = MugshotUserFacingError.message(for: error, context: .social)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func existingCafeState(for remoteCafeId: UUID) -> (isFavorite: Bool, wantToTry: Bool) {
        guard let cafe = dataManager.appData.cafes.first(where: {
            $0.remoteCafeId == remoteCafeId || $0.id == remoteCafeId
        }) else {
            return (false, false)
        }

        return (cafe.isFavorite, cafe.wantToTry)
    }

    private func updateRemoteVisit(id: UUID, socialState: RemoteVisitSocialState) {
        guard let viewer = authModel.authenticatedUser?.id else { return }
        RemoteFeedMemoryCache.shared.updateSocialState(socialState, visitID: id, viewerID: viewer)
        guard loadedFeedKey == feedTaskID,
              let index = remoteVisits.firstIndex(where: { $0.id == id }) else { return }
        remoteVisits[index] = remoteVisits[index].updatingSocialState(socialState)
    }
}

struct RemoteFeedVisitCard: View {
    let visit: RemoteVisitSummary
    let isCafeSaved: Bool
    let isSocialActionInFlight: Bool
    var isSavingCafe = false
    let showsRecommendationReason: Bool
    let onOpen: () -> Void
    var onAuthorTap: (() -> Void)? = nil
    var onMediaOpen: ((String) -> Void)? = nil
    var onCafeTap: (() -> Void)? = nil
    let onLike: () -> Void
    var onReaction: ((PostReactionKind) -> Void)? = nil
    let onSaveCafe: () -> Void
    let onComment: () -> Void

    var onLikers: (() -> Void)? = nil
    var viewerID: UUID? = nil
    var links: SipPostLinks? = nil
    var onJournal: ((SipDetailJournalSide, String?) -> Void)? = nil
    var onSend: (() -> Void)? = nil
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var isVisible = false
    @State private var preview: (request: FeedReactionPreviewRequest, people: [ReactionPeoplePage.Person])?

    private var previewRequest: FeedReactionPreviewRequest? {
        guard let viewerID, isVisible, tabIsActive, !isSocialActionInFlight, visit.socialState.likeCount > 0 else {
            return nil
        }
        return FeedReactionPreviewRequest(viewerID: viewerID, visitID: visit.id, state: visit.socialState.reactionState)
    }

    private var canSave: Bool { visit.visit.journalContext == .cafe && visit.cafe != nil }

    var body: some View {
        SipCardRatingsView(summary: visit) { ratings in
            MugshotFeedPostCard(
                presentation: presentation(ratings: ratings),
                onOpen: onOpen,
                onAuthorTap: onAuthorTap,
                onCafeTap: visit.visit.journalContext == .cafe ? onCafeTap : nil,
                onMediaOpen: onMediaOpen,
                onSave: canSave && !isSavingCafe ? onSaveCafe : nil,
                onDoubleTap: {
                    if !isSocialActionInFlight && !visit.socialState.currentUserHasLiked { onLike() }
                },
                links: links, onJournal: onJournal,
                onLikers: visit.socialState.likeCount > 0 ? onLikers : nil,
                onSend: onSend
            ) {
                if visit.socialState.likeCount > 0, let onLikers {
                    FeedLikers(
                        people: preview?.request == previewRequest ? preview?.people ?? [] : [],
                        reactions: visit.socialState.reactionState,
                        onOpen: onLikers
                    )
                }
                footer
            }
        }
        .accessibilityIdentifier("feed.remoteVisitCard.\(visit.id.uuidString)")
        .onScrollVisibilityChange(threshold: 0.02) { isVisible = $0 }
        .task(id: previewRequest) {
            guard let request = previewRequest else {
                if !tabIsActive || visit.socialState.likeCount == 0 { preview = nil }
                return
            }
            // Fetch only a visible row's first three subjects. The RPC
            // checks both visit access and the caller's relationship to each.
            let page = try? await ReactionPeopleService().page(visitID: request.visitID, limit: 3)
            guard !Task.isCancelled, request == previewRequest else { return }
            preview = (request, Array((page?.people ?? []).prefix(3)))
        }
    }

    private func presentation(ratings: SipCardRatings) -> MugshotFeedPostPresentation {
        MugshotFeedPostPresentation(
            visitID: visit.id,
            mediaSources: feedMediaSources,
            drinkName: visit.visit.drinkDisplayName,
            locationName: visit.locationTitle,
            locationDetail: visit.visit.journalContext == .cafe
                ? MugshotPostLocationLine.locality(
                    address: visit.cafe?.address,
                    cityState: visit.visit.cityState,
                    city: visit.cafe?.city
                ) : nil,
            ratings: ratings,
            caption: consumerPreviewCaption(visit.visit.caption),
            authorName: viewerID == visit.visit.userId ? "You" : visit.authorDisplayName,
            username: visit.authorUsername,
            avatarURL: visit.author?.avatarURL,
            timestamp: FeedTimeLabel.string(for: visit.visit.createdAtDate),
            recommendation: showsRecommendationReason
                ? visit.recommendationReason?.remoteTrimmedNonEmpty
                    ?? "Your Mix blends friend activity, recent sips, your taste, and nearby cafes."
                : nil,
            recommendationSystemImage: recommendationIcon,
            hasReactions: visit.socialState.likeCount > 0 && onLikers != nil,
            isSaved: isCafeSaved
        )
    }

    private var feedMediaSources: [MugshotPostMediaSource] {
        let references = visit.photoURLs
        guard !references.isEmpty else {
            return [.placeholder(
                usesMugsyFallback: visit.usesMugsyPhotoFallback,
                stableID: visit.id.uuidString
            )]
        }
#if DEBUG
        return references.map { reference in
            reference.hasPrefix("asset://")
                ? .asset(String(reference.dropFirst("asset://".count)))
                : .remote(reference)
        }
#else
        return references.map(MugshotPostMediaSource.remote)
#endif
    }

    private var recommendationIcon: String {
        switch visit.recommendationReasonType {
        case "friend_activity": return "person.2.fill"
        case "taste_match": return "slider.horizontal.3"
        case "saved_cafe": return "bookmark.fill"
        case "journal_evidence": return "book.closed.fill"
        default: return "sparkles"
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(PostReactionKind.allCases) { reaction in
                    Button {
                        onReaction?(reaction)
                    } label: {
                        Label(reaction.title, systemImage: reaction.systemImage)
                    }
                }
            } label: {
                FeedSocialLabel(
                    count: visit.socialState.likeCount,
                    icon: reactionIcon,
                    active: visit.socialState.currentUserHasLiked
                )
            } primaryAction: {
                onLike()
            }
            .buttonStyle(.plain)
            .disabled(isSocialActionInFlight)
            .accessibilityAddTraits(visit.socialState.currentUserHasLiked ? .isSelected : [])
            .accessibilityLabel(
                visit.socialState.currentUserHasLiked
                    ? "Remove reaction, \(MugshotCount.reactions(visit.socialState.likeCount))"
                    : "Like, \(MugshotCount.reactions(visit.socialState.likeCount))"
            )
            .accessibilityHint("Long press to choose Like, Love, Laugh, or Yummy")
            .accessibilityAction(named: Text("React with Like")) { onReaction?(.like) }
            .accessibilityAction(named: Text("React with Love")) { onReaction?(.love) }
            .accessibilityAction(named: Text("React with Laugh")) { onReaction?(.laugh) }
            .accessibilityAction(named: Text("React with Yummy")) { onReaction?(.yummy) }

            Button(action: onComment) {
                FeedSocialLabel(count: visit.socialState.commentCount, icon: "bubble.right")
            }
            .buttonStyle(.plain)
            .disabled(isSocialActionInFlight)
            .accessibilityLabel("Comment, \(MugshotCount.comments(visit.socialState.commentCount))")
            .accessibilityHint("Opens visit details and the comment field")

            Spacer(minLength: 0)
            if canSave {
                FeedSaveButton(saved: isCafeSaved, action: onSaveCafe)
                    .disabled(isSavingCafe)
            } else if let onSend {
                Button(action: onSend) { Label("Send", systemImage: "paperplane").font(.subheadline) }
                    .buttonStyle(.plain).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var reactionIcon: String {
        switch visit.socialState.viewerReaction {
        case .none: "heart"
        case .like, .love: "heart.fill"
        case .laugh: PostReactionKind.laugh.systemImage
        case .yummy: PostReactionKind.yummy.systemImage
        }
    }
}

private struct FeedReactionPreviewRequest: Equatable {
    let viewerID: UUID
    let visitID: UUID
    let state: VisitReactionState
}

private struct FeedLikers: View {
    let people: [ReactionPeoplePage.Person]
    let reactions: VisitReactionState
    let onOpen: () -> Void

    private var total: Int { reactions.totalCount }
    private var onlyLikes: Bool {
        reactions.likeCount == total && people.allSatisfy { $0.reaction_kind == .like }
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                if let first = people.first {
                    HStack(spacing: -7) {
                        ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                            MugshotAvatar(name: person.display_name, size: 22, imageURL: person.avatar_url)
                                .overlay(Circle().strokeBorder(Color.creamWhite, lineWidth: 1.5))
                                .accessibilityHidden(true)
                                .zIndex(-Double(index))
                        }
                    }
                    Text(onlyLikes ? "Liked by " : "Reacted to by ") + Text(first.display_name).fontWeight(.semibold)
                        + (total > 1 ? Text(" and ") + Text("others").fontWeight(.semibold) : Text(""))
                } else {
                    Text("View \(MugshotCount.reactions(total))")
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 14))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -9)
        .accessibilityHint("Opens the people who reacted")
    }
}

private struct FeedSocialLabel: View {
    let count: Int
    let icon: String
    var active = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(active ? Color.mugshotSageText : .espressoBrown)
                .scaleEffect(x: icon == "bubble.right" ? -1 : 1, y: 1)
            Text(icon == "bubble.right"
                ? (count == 0 ? "Reply" : "\(count) " + (count == 1 ? "reply" : "replies"))
                : (count == 0 ? "Like" : String(count)))
                .font(.subheadline.weight(.medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.82)
        }
        .frame(minWidth: icon == "bubble.right" ? 56 : 60, minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct FeedSaveButton: View {
    let saved: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.system(size: 20))
                Text(saved ? "Saved" : "Save cafe").font(.subheadline.weight(.medium))
                    .lineLimit(1).minimumScaleFactor(0.82)
            }
            .foregroundStyle(saved ? Color.mugshotSageText : .espressoBrown)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(saved ? .isSelected : [])
        .accessibilityLabel(saved ? "Unsave cafe" : "Save cafe")
    }
}

enum FeedTimeLabel {
    static func string(for date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<60: return "Now"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86400: return "\(seconds / 3600)h"
        case ..<604800: return "\(seconds / 86400)d"
        default: return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

extension RemoteVisitSummary {
    func matchesFeedSearch(_ rawQuery: String) -> Bool {
        let normalizedQuery = rawQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        guard !normalizedQuery.isEmpty else { return true }

        let searchableText = [
            authorDisplayName,
            authorUsername,
            visit.drinkDisplayName,
            visit.caption,
            locationTitle,
            locationSubtitle ?? "",
            visit.contextDisplayName
        ]
        .joined(separator: " ")
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        return normalizedQuery
            .split(whereSeparator: \.isWhitespace)
            .allSatisfy { searchableText.contains(String($0)) }
    }
}

func consumerPreviewCaption(_ caption: String) -> String? {
    let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let lowercased = trimmed.lowercased()
    let internalMarkers = [
        "smoke",
        "photo-required",
        "ui pass",
        "polish pass"
    ]

    guard !internalMarkers.contains(where: lowercased.contains) else {
        return nil
    }

    return trimmed
}

struct VisitCard: View {
    let visit: Visit
    @ObservedObject var dataManager: DataManager
    var onOpen: (() -> Void)? = nil
    var onMediaOpen: ((String) -> Void)? = nil
    var onCafeTap: (() -> Void)? = nil
    var onComment: (() -> Void)? = nil
    var onJournal: ((SipDetailJournalSide, String?) -> Void)? = nil
    
    var cafe: Cafe? {
        dataManager.getCafe(id: visit.cafeId)
    }
    
    var user: User? {
        dataManager.appData.currentUser?.id == visit.userId ? dataManager.appData.currentUser : nil
    }
    
    var isLiked: Bool {
        guard let currentUserId = dataManager.appData.currentUser?.id else { return false }
        return visit.isLikedBy(userId: currentUserId)
    }

    var body: some View {
        MugshotFeedPostCard(
            presentation: MugshotFeedPostPresentation(
                visitID: visit.id,
                mediaSources: localMediaSources,
                drinkName: localDrinkDisplayName,
                locationName: localLocationName,
                locationDetail: localLocationDetail,
                ratings: SipCardRatings(visit: visit, social: true),
                caption: consumerPreviewCaption(visit.caption),
                authorName: user == nil ? "Mugshot User" : "You",
                username: user?.username ?? "user",
                avatarURL: user?.avatarImageName,
                timestamp: FeedTimeLabel.string(for: visit.createdAt),
                recommendation: nil,
                recommendationSystemImage: "sparkles",
                hasReactions: isLiked,
                isSaved: cafe?.isFavorite == true
            ),
            onOpen: { onOpen?() },
            onCafeTap: visit.context == .cafe ? onCafeTap : nil,
            onMediaOpen: onMediaOpen,
            onSave: visit.context == .cafe && cafe != nil ? saveLocalCafe : nil,
            onDoubleTap: { if !isLiked { toggleLike() } },
            onJournal: onJournal
        ) {
            if isLiked, let viewer = dataManager.appData.currentUser {
                HStack(spacing: 8) {
                    MugshotAvatar(name: viewer.displayNameOrUsername, size: 22, imageURL: viewer.avatarImageName)
                        .accessibilityHidden(true)
                    Text(visit.likeCount > 1 ? "Liked by you and others" : "Liked by you")
                        .font(.system(size: 14))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 26)
            }
            localFooter
        }
        .accessibilityIdentifier("feed.localVisitCard.\(visit.id.uuidString)")
    }

    private var localMediaSources: [MugshotPostMediaSource] {
        guard !visit.photos.isEmpty else {
            return [.placeholder(
                usesMugsyFallback: visit.v3Reflection?.photoFallback == .mugsyMissedPhoto,
                stableID: visit.id.uuidString
            )]
        }
        var ordered = visit.photos
        if let poster = visit.posterImagePath,
           let index = ordered.firstIndex(of: poster) {
            ordered.remove(at: index)
            ordered.insert(poster, at: 0)
        }
        var seen = Set<String>()
        return ordered.filter { seen.insert($0).inserted }.map(MugshotPostMediaSource.local)
    }

    private var localLocationName: String {
        visit.context == .cafe
            ? cafe?.consumerDisplayName ?? "Cafe"
            : visit.locationName?.remoteTrimmedNonEmpty ?? visit.context.locationFallback
    }

    private var localLocationDetail: String? {
        guard visit.context == .cafe else { return nil }
        return MugshotPostLocationLine.locality(from: cafe?.address)
    }

    private var localFooter: some View {
        HStack(spacing: 6) {
            Button(action: toggleLike) {
                FeedSocialLabel(count: visit.likeCount, icon: isLiked ? "heart.fill" : "heart", active: isLiked)
            }
            .accessibilityLabel("\(isLiked ? "Unlike" : "Like"), \(MugshotCount.likes(visit.likeCount))")
            .accessibilityAddTraits(isLiked ? .isSelected : [])

            Button(action: { (onComment ?? onOpen)?() }) {
                FeedSocialLabel(count: visit.commentCount, icon: "bubble.right")
            }
            .accessibilityLabel("Comment, \(MugshotCount.comments(visit.commentCount))")

            Spacer(minLength: 0)
            if visit.context == .cafe, let cafe {
                FeedSaveButton(saved: cafe.isFavorite, action: saveLocalCafe)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
    }

    private func toggleLike() {
        guard let userID = dataManager.appData.currentUser?.id else { return }
        let action: MugshotAnalyticsMutationAction = isLiked ? .removed : .added
        dataManager.toggleVisitLike(visit.id, userId: userID)
        MugshotAnalytics.shared.capture(.sipLiked(action: action, surface: .feed))
    }

    private func saveLocalCafe() {
        guard let cafe else { return }
        dataManager.setCafeState(cafeId: cafe.id, isFavorite: !cafe.isFavorite, wantToTry: cafe.wantToTry)
        MugshotAnalytics.shared.capture(
            .cafeStateChanged(state: .favorite, action: cafe.isFavorite ? .removed : .added, surface: .feed)
        )
    }

    private var localDrinkDisplayName: String {
        visit.journalDrinkName
    }
}

struct VisitDetailView: View {
    @ObservedObject var dataManager: DataManager
    @State private var visit: Visit
    let presentationMode: SipDetailPresentationMode
    let opensComments: Bool
    let initialJournalSide: SipDetailJournalSide?
    let fromFeed: Bool
    let onCafeRequested: ((Cafe) -> Void)?
    @Environment(\.dismiss) var dismiss
    @State private var commentText = ""
    @State private var selectedPhotoIndex = 0
    @FocusState private var isCommentFocused: Bool
    @State private var showEdit = false
    @State private var showDeleteAlert = false
    @State private var showMoreActions = false
    @State private var photoViewerPresentation: SipDetailPhotoViewerPresentation?
    @State private var selectedCafeRoute: CanonicalCafeRoute?
    
    init(
        visit: Visit,
        dataManager: DataManager,
        presentationMode: SipDetailPresentationMode = .pushed,
        initialPhotoCacheKey: String? = nil,
        opensComments: Bool = false,
        initialJournalSide: SipDetailJournalSide? = nil,
        fromFeed: Bool = false,
        onCafeRequested: ((Cafe) -> Void)? = nil
    ) {
        self._visit = State(initialValue: visit)
        var orderedPhotos = visit.photos
        if let poster = visit.posterImagePath,
           let posterIndex = orderedPhotos.firstIndex(of: poster) {
            orderedPhotos.remove(at: posterIndex)
            orderedPhotos.insert(poster, at: 0)
        }
        let initialIndex = initialPhotoCacheKey.flatMap { key in
            orderedPhotos.firstIndex {
                MugshotPostMediaSource.local($0).cacheKey == key
            }
        } ?? 0
        self._selectedPhotoIndex = State(initialValue: initialIndex)
        self.dataManager = dataManager
        self.presentationMode = presentationMode
        self.opensComments = opensComments
        self.initialJournalSide = initialJournalSide
        self.fromFeed = fromFeed
        self.onCafeRequested = onCafeRequested
    }
    
    var cafe: Cafe? {
        dataManager.getCafe(id: visit.cafeId)
    }
    
    var user: User? {
        dataManager.appData.currentUser?.id == visit.userId ? dataManager.appData.currentUser : nil
    }
    
    var isLiked: Bool {
        guard let currentUserId = dataManager.appData.currentUser?.id else { return false }
        return visit.isLikedBy(userId: currentUserId)
    }
    
    var comments: [Comment] {
        dataManager.getComments(for: visit.id)
    }
    
    @ViewBuilder
    var body: some View {
        if presentationMode == .postSave {
            NavigationStack { detailScene }
        } else {
            detailScene
        }
    }

    private var detailScene: some View {
        SipDetailScreen(
            presentation: sharedPresentation,
            selectedPhotoIndex: $selectedPhotoIndex,
            commentText: $commentText,
            commentFocus: $isCommentFocused,
            isWorking: false,
            statusMessage: nil,
            mentionSuggestions: [],
            composerMentionTokens: [],
            onAction: perform,
            onSubmitComment: addComment,
            onReply: { _ in },
            onCommentAction: { _, _ in },
            onCancelReply: {},
            onSelectMention: { _ in },
            onPhotoTap: { index in
                let photos = sharedPresentation.content.photos
                guard photos.indices.contains(index) else { return }
                photoViewerPresentation = SipDetailPhotoViewerPresentation(
                    photos: photos,
                    initialIndex: index,
                    drinkName: sharedPresentation.content.drinkName,
                    locationName: sharedPresentation.content.locationName
                )
            },
            onCafeTap: visit.context == .cafe ? openLocalCafe : nil,
            onRecipeAction: { _ in },
            onTaggedAccount: { _ in },
            onCommentMention: { _ in },
            onRemoveOwnTag: {},
            opensComments: opensComments,
            initialJournalSide: initialJournalSide,
            fromFeed: fromFeed
        )
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .mugshotBottomNavHidden(!fromFeed || presentationMode != .pushed || isCommentFocused)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { localDetailToolbar }
        .toolbarBackground(Color.creamWhite, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onAppear(perform: refreshVisit)
        .sheet(isPresented: $showEdit) {
            SipDetailEditForm(
                summary: sharedPresentation.content,
                initialVisibility: visit.visibility,
                allowsPrivateNoteEditing: visit.v3Reflection == nil,
                onSave: saveLocalVisitEdits
            )
            .modifier(MugshotDebugDynamicTypeModifier())
        }
        .sheet(isPresented: $showDeleteAlert) {
            SipDeleteConfirmationSheet(isDeleting: false, errorMessage: nil) {
                dataManager.deleteVisit(id: visit.id)
                dismiss()
            }
            .presentationDetents([.height(340)])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $selectedCafeRoute) { route in
            if let cafe = route.cafe {
                CafeDetailView(
                    cafe: cafe,
                    dataManager: dataManager,
                    initialDetent: .medium
                )
            } else {
                CanonicalCafeUnavailableView(cafeID: route.cafeID)
            }
        }
        .fullScreenCover(item: $photoViewerPresentation) { presentation in
            SipDetailPhotoViewer(presentation: presentation)
        }
        .confirmationDialog("Sip actions", isPresented: $showMoreActions, titleVisibility: .visible) {
            ForEach(sharedPresentation.capabilities.menuActions) { action in
                Button(action.title, role: action == .delete ? .destructive : nil) {
                    perform(action)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ToolbarContentBuilder
    private var localDetailToolbar: some ToolbarContent {
        if sharedPresentation.showsPost(fromFeed: fromFeed) {
            SipPostToolbar(presentation: sharedPresentation, mode: presentationMode, perform: perform)
        } else {
            ownerToolbar
        }
    }

    @ToolbarContentBuilder private var ownerToolbar: some ToolbarContent {
        MugshotToolbarAction(placement: .topBarLeading) {
            Button { dismiss() } label: {
                Image(systemName: presentationMode.dismissIcon)
                    .font(.system(size: 17, weight: .semibold))
                    .sipDetailToolbarIcon()
            }
            .accessibilityLabel(presentationMode.dismissLabel)
        }

        ToolbarItem(placement: .principal) {
            SipDetailByline(model: sharedPresentation.content, onAuthorTap: nil)
        }

        MugshotToolbarAction(placement: .topBarTrailing) {
            if isOwnVisit {
                SipDetailMenu(presentation: sharedPresentation, onAction: perform) {
                    EmptyView()
                }
            }
        }
    }

    private var sharedPresentation: SipDetailPresentation {
        SipDetailPresentationAdapter.local(
            visit: visit,
            cafe: cafe,
            user: user,
            comments: comments,
            isCafeSaved: cafe?.isFavorite == true
        )
    }

    private func openLocalCafe() {
        if let cafe, let onCafeRequested {
            onCafeRequested(cafe)
        } else {
            selectedCafeRoute = CanonicalCafeRoute(
                cafeID: visit.cafeId,
                cafe: cafe
            )
        }
    }

    private func perform(_ action: SipDetailAction) {
        switch action {
        case .like:
            toggleLocalLike()
        case .comment, .share, .report, .block, .correctDrink, .repeatSip, .recommend:
            break
        case .saveCafe:
            toggleLocalCafeFavorite()
        case .more:
            showMoreActions = true
        case .edit:
            showEdit = true
        case .delete:
            showDeleteAlert = true
        }
    }

    @MainActor
    private func saveLocalVisitEdits(
        caption: String,
        notes: String,
        visibility: VisitVisibility
    ) async -> SipDetailEditSaveResult {
        var updated = visit
        updated.caption = caption
        updated.notes = notes.remoteTrimmedNonEmpty
        updated.visibility = visibility
        dataManager.updateVisit(updated)
        visit = updated
        return .success
    }

    private var isOwnVisit: Bool {
        dataManager.appData.currentUser?.id == visit.userId
    }

    private var localDrinkDisplayName: String {
        visit.journalDrinkName
    }

    private var localAuthorName: String {
        isOwnVisit ? "Your sip" : (user?.displayNameOrUsername ?? "Mugshot User")
    }

    private var localUsername: String {
        "@\(user?.username ?? "user")"
    }

    private var localTopControls: some View {
        HStack(spacing: 12) {
            SipTopBarButton(systemImage: "xmark") {
                dismiss()
            }
            .accessibilityLabel("Close sip")

            Spacer()

            if isOwnVisit {
                Menu {
                    Button {
                        showEdit = true
                    } label: {
                        Label("Edit Sip", systemImage: "pencil")
                    }

                    Button(role: .destructive) {
                        showDeleteAlert = true
                    } label: {
                        Label("Delete Sip", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.espressoBrown)
                        .frame(width: 42, height: 42)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(Color.foamWhite.opacity(0.72), lineWidth: 1))
                        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 6)
                }
                .accessibilityLabel("Sip actions")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var localHeroSection: some View {
        ZStack(alignment: .bottomLeading) {
            localPhotoPager

            LinearGradient(
                colors: [
                    .black.opacity(0.02),
                    .black.opacity(0.18),
                    .black.opacity(0.72)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            SipMemoryHeroOverlay(
                authorTitle: localAuthorName,
                avatarName: user?.displayNameOrUsername ?? "User",
                username: localUsername,
                timestamp: SipDetailFormat.relative(visit.createdAt),
                drinkName: localDrinkDisplayName,
                locationTitle: visit.context == .cafe
                    ? (cafe?.consumerDisplayName ?? "Cafe")
                    : (visit.locationName?.remoteTrimmedNonEmpty ?? visit.context.locationFallback),
                locationSubtitle: cafe?.address.isEmpty == false ? cafe?.address : nil,
                score: visit.overallScore,
                visibilityLabel: localAudienceLabel,
                isOwnSip: isOwnVisit
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 500)
        .clipped()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(localDrinkDisplayName) at \(cafe?.consumerDisplayName ?? "Cafe"), rated \(visit.overallScore > 0 ? String(format: "%.1f", visit.overallScore) : "Unrated")")
    }

    @ViewBuilder
    private var localPhotoPager: some View {
        let orderedPhotos = getOrderedPhotos(for: visit)

        if orderedPhotos.isEmpty {
            SipEmptyPhotoBackdrop(
                title: "No photo saved",
                message: "This sip still has its taste memory, notes, and social thread.",
                stableID: visit.id.uuidString
            )
        } else {
            TabView(selection: $selectedPhotoIndex) {
                ForEach(Array(orderedPhotos.enumerated()), id: \.offset) { index, photoPath in
                    PhotoImageView(photoPath: photoPath)
                        .tag(index)
                        .overlay(alignment: .topTrailing) {
                            if orderedPhotos.count > 1 {
                                SipPhotoCountBadge(
                                    current: selectedPhotoIndex + 1,
                                    total: orderedPhotos.count
                                )
                                .padding(.top, 64)
                                .padding(.trailing, 18)
                            }
                        }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: orderedPhotos.count > 1 ? .automatic : .never))
        }
    }

    private var localMemoryPanel: some View {
        SipDetailPanel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    MugshotAvatar(name: user?.displayNameOrUsername ?? "User", size: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(isOwnVisit ? "Saved to your journal" : "Posted by \(user?.displayNameOrUsername ?? "Mugshot User")")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.espressoBrown)
                            .lineLimit(2)

                        Text(SipDetailFormat.timestamp(visit.createdAt))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.tertiaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)
                }

                if let caption = consumerPreviewCaption(visit.caption) {
                    MentionText(text: caption, mentions: visit.mentions)
                        .font(.system(size: 17))
                        .foregroundColor(.espressoBrown.opacity(0.82))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(isOwnVisit ? "No public tasting note yet." : "No tasting note was shared with this sip.")
                        .font(.system(size: 15))
                        .foregroundColor(.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SipTagGrid(tags: localTags)
            }
        }
    }

    private var localActionShelf: some View {
        SipDetailPanel {
            VStack(alignment: .leading, spacing: 14) {
                Text("Sip actions")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.espressoBrown)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        SipActionButton(
                        title: isLiked ? "Liked" : "Like",
                        value: "\(visit.likeCount)",
                        systemImage: isLiked ? "heart.fill" : "heart",
                        isActive: isLiked,
                        isEnabled: dataManager.appData.currentUser != nil
                    ) {
                        toggleLocalLike()
                    }

                        SipActionButton(
                        title: "Comment",
                        value: "\(visit.commentCount)",
                        systemImage: "bubble.right",
                        isActive: isCommentFocused,
                        isEnabled: dataManager.appData.currentUser != nil
                    ) {
                        isCommentFocused = true
                    }

                        if visit.context == .cafe, cafe != nil {
                            SipActionButton(
                            title: cafe?.isFavorite == true ? "Saved" : "Save",
                            value: nil,
                            systemImage: cafe?.isFavorite == true ? "bookmark.fill" : "bookmark",
                            isActive: cafe?.isFavorite == true,
                            isEnabled: true
                        ) {
                            toggleLocalCafeFavorite()
                        }

                        }

                        SipShareButton(
                        payload: SipShareCardPayload(
                            visitID: visit.id,
                            visibility: visit.visibility,
                            isOwner: user?.id == visit.userId,
                            isRemote: false,
                            authorName: user?.displayNameOrUsername ?? "Mugshot user",
                            authorUsername: user?.username,
                            drinkName: localDrinkDisplayName,
                            cafeName: cafe?.consumerDisplayName ?? visit.locationName ?? "Cafe",
                            locationDetail: visit.context == .cafe
                                ? MugshotPostLocationLine.locality(from: cafe?.address)
                                : nil,
                            rating: visit.overallScore,
                            date: visit.createdAt,
                            publicCaption: consumerPreviewCaption(visit.caption),
                            remotePhotoURL: nil,
                            localPhotoPath: visit.posterImagePath
                        )
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var localPrivateNote: some View {
        if isOwnVisit,
           let notes = visit.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !notes.isEmpty {
            SipPrivateNotePanel(text: notes)
        }
    }

    private var localCommentsSection: some View {
        SipDetailPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Conversation")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.espressoBrown)

                    Spacer()

                    Text("\(visit.commentCount)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.espressoBrown.opacity(0.66))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.sandBeige.opacity(0.50))
                        .clipShape(Capsule())
                }

                if comments.isEmpty {
                    Text("No comments yet.")
                        .font(.system(size: 14))
                        .foregroundColor(.tertiaryText)
                        .padding(.vertical, 2)
                } else {
                    VStack(spacing: 10) {
                        ForEach(comments) { comment in
                            CommentRow(comment: comment, dataManager: dataManager)
                        }
                    }
                }

                if dataManager.appData.currentUser != nil {
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField("Add a thought", text: $commentText, axis: .vertical)
                            .mugshotFormField()
                            .focused($isCommentFocused)
                            .lineLimit(1...4)
                            .submitLabel(.send)

                        Button(action: addComment) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 42, height: 42)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Post comment")
                    }
                }
            }
        }
    }

    private var localTags: [SipTag] {
        var tags = [
            SipTag(title: visit.visibility.rawValue, systemImage: visibilityIcon(for: visit.visibility), isActive: true),
            SipTag(title: visit.drinkType.rawValue, systemImage: "tag.fill", isActive: false)
        ]

        if localDrinkDisplayName != visit.drinkType.rawValue {
            tags.append(SipTag(title: localDrinkDisplayName, systemImage: "sparkles", isActive: false))
        }

        tags.append(SipTag(title: SipDetailFormat.relative(visit.createdAt), systemImage: "clock.fill", isActive: false))

        return tags
    }

    private var localAudienceLabel: String {
        if isOwnVisit {
            return visit.visibility.rawValue
        }

        switch visit.visibility {
        case .private:
            return "Private sip"
        case .friends:
            return "Friend sip"
        case .everyone:
            return "Public sip"
        }
    }

    private func refreshVisit() {
        if let updatedVisit = dataManager.getVisit(id: visit.id) {
            visit = updatedVisit
            selectedPhotoIndex = min(selectedPhotoIndex, max(0, getOrderedPhotos(for: updatedVisit).count - 1))
        }
    }

    private func toggleLocalLike() {
        guard let userId = dataManager.appData.currentUser?.id else {
            return
        }

        let action: MugshotAnalyticsMutationAction = visit.likedByUserIds.contains(userId)
            ? .removed
            : .added
        dataManager.toggleVisitLike(visit.id, userId: userId)
        MugshotAnalytics.shared.capture(
            .sipLiked(action: action, surface: .sipDetail)
        )
        refreshVisit()
    }

    private func toggleLocalCafeFavorite() {
        guard let cafe else {
            return
        }

        dataManager.setCafeState(
            cafeId: cafe.id,
            isFavorite: !cafe.isFavorite,
            wantToTry: cafe.wantToTry
        )
        MugshotAnalytics.shared.capture(
            .cafeStateChanged(
                state: .favorite,
                action: cafe.isFavorite ? .removed : .added,
                surface: .sipDetail
            )
        )
    }

    private func toggleLocalCafeWantToTry() {
        guard let cafe else {
            return
        }

        dataManager.setCafeState(
            cafeId: cafe.id,
            isFavorite: cafe.isFavorite,
            wantToTry: !cafe.wantToTry
        )
        MugshotAnalytics.shared.capture(
            .cafeStateChanged(
                state: .wantToTry,
                action: cafe.wantToTry ? .removed : .added,
                surface: .sipDetail
            )
        )
    }

    private func visibilityIcon(for visibility: VisitVisibility) -> String {
        switch visibility {
        case .private:
            return "lock.fill"
        case .friends:
            return "person.2.fill"
        case .everyone:
            return "globe"
        }
    }
    
    private func addComment() {
        guard let userId = dataManager.appData.currentUser?.id,
              !commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        
        dataManager.addComment(to: visit.id, userId: userId, text: commentText)
        MugshotAnalytics.shared.capture(
            .commentAdded(surface: .sipDetail)
        )
        commentText = ""
        isCommentFocused = false
        
        // Refresh visit to get updated comments
        if let updatedVisit = dataManager.getVisit(id: visit.id) {
            visit = updatedVisit
        }
    }

    private func detailLine(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.espressoBrown)

            Spacer(minLength: 12)

            Text(value)
                .font(.system(size: 14))
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.trailing)
        }
    }
    
    // Simple edit screen for a sip (caption, notes, ratings, visibility)
    struct EditVisitView: View {
        @Environment(\.dismiss) var dismiss
        @ObservedObject var dataManager: DataManager
        @State private var editableVisit: Visit
        var onSave: (Visit) -> Void
        
        init(visit: Visit, dataManager: DataManager, onSave: @escaping (Visit) -> Void) {
            self._editableVisit = State(initialValue: visit)
            self.dataManager = dataManager
            self.onSave = onSave
        }
        
        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Caption
                        VStack(alignment: .leading, spacing: 8) {
                            MugshotSectionTitle(title: "Public note")
                            TextField("What should people remember?", text: $editableVisit.caption, axis: .vertical)
                                .lineLimit(3...6)
                                .mugshotFormField()
                        }
                        
                        // Notes
                        VStack(alignment: .leading, spacing: 8) {
                            MugshotSectionTitle(title: "Private note")
                            TextField("Only visible to you", text: Binding(get: { editableVisit.notes ?? "" }, set: { editableVisit.notes = $0 }), axis: .vertical)
                                .lineLimit(3...8)
                                .mugshotFormField()
                        }
                        
                        // Visibility
                        VStack(alignment: .leading, spacing: 8) {
                            MugshotSectionTitle(title: "Audience")
                            MugshotSegmentedControl(
                                options: [VisitVisibility.private, .friends, .everyone],
                                selection: $editableVisit.visibility,
                                title: { $0.rawValue },
                                icon: { visibilityIcon(for: $0) }
                            )
                        }
                    }
                    .padding()
                    .cardStyle(radius: DesignSystem.Radius.heroCard)
                    .padding()
                }
                .background(Color.creamWhite)
                .navigationTitle("Edit sip")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") { dismiss() }
                            .foregroundColor(.espressoBrown)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Save") {
                            dataManager.updateVisit(editableVisit)
                            onSave(editableVisit)
                            dismiss()
                        }
                        .foregroundColor(.mugshotMint)
                    }
                }
            }
        }

        private func visibilityIcon(for visibility: VisitVisibility) -> String {
            switch visibility {
            case .private:
                return "lock.fill"
            case .friends:
                return "person.2.fill"
            case .everyone:
                return "globe"
            }
        }
    }
    
    private func timeAgoString(from date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
    
    // Helper to get ordered photos (poster first, then rest)
    private func getOrderedPhotos(for visit: Visit) -> [String] {
        guard !visit.photos.isEmpty else { return [] }
        
        var ordered = visit.photos
        if let posterPath = visit.posterImagePath,
           let posterIndex = ordered.firstIndex(of: posterPath) {
            // Move poster to front
            ordered.remove(at: posterIndex)
            ordered.insert(posterPath, at: 0)
        }
        return ordered
    }
}

struct CommentRow: View {
    let comment: Comment
    @ObservedObject var dataManager: DataManager
    
    var user: User? {
        // For now, use current user. Later, fetch by comment.userId
        dataManager.appData.currentUser?.id == comment.userId ? dataManager.appData.currentUser : nil
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MugshotAvatar(name: user?.username ?? "User", size: 40)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("@\(user?.username ?? "user")")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.espressoBrown)
                
                MentionText(text: comment.text, mentions: comment.mentions)
                    .font(.system(size: 14))
                    .foregroundColor(.secondaryText)
                
                Text(timeAgoString(from: comment.createdAt))
                    .font(.system(size: 12))
                    .foregroundColor(.espressoBrown.opacity(0.6))
            }
            
            Spacer()
        }
        .padding()
        .background(Color.sandBeige.opacity(0.46))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
    }
    
    private func timeAgoString(from date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
