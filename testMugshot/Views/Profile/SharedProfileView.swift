import CoreLocation
import MapKit
import SwiftUI
import UIKit

enum SharedProfileSource: Equatable {
    case user(UUID, asEveryone: Bool)
    case share(slug: String)
}

/// A username is an exact identifier. Give long handles wrap opportunities
/// without system hyphenation. VoiceOver always reads the original username.
struct MugshotHandleText: View {
    let username: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let display = textSize.isAccessibilitySize
            ? username.map(String.init).joined(separator: "\u{200B}")
            : username
        Text(verbatim: "@" + display)
            .accessibilityLabel("@" + username)
    }
}

@MainActor
struct SharedProfileView: View {
    let source: SharedProfileSource
    @ObservedObject var dataManager: DataManager
    var navigationTitle = "Profile"
    var showsOwnerControls = false
    var supplementaryContent: AnyView?
    var onEditProfile: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var previewFixture: EditorialProfileFixture?

    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var projection: SharedProfileProjection?
    @State private var sips: [PublicProfileVisit] = []
    @State private var cafes: [SharedProfilePublicCafe] = []
    @State private var taggedSips: [PublicProfileVisit] = []
    @State private var selectedTab: SharedProfileTab = .mugshots
    @State private var selectedVisit: RemoteVisitSummary?
    @State private var selectedCafe: Cafe?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var canLoadMore = true
    @State private var canLoadMoreTagged = true
    @State private var errorMessage: String?
    @State private var profileSharePresentation: ProfileSharePresentation?
    @State private var isPreparingProfileShare = false
    @State private var showsEveryonePreview = false
    @State private var showsFriends = false
    @State private var showsFavoriteEditor = false
    @State private var hiddenProfileSip: PublicProfileVisit?
    @State private var profileActionBusy = false

    private var tabAnimation: Animation? {
        (motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast
    }

    var body: some View {
        Group {
            if let projection {
                profileBody(projection)
            } else if isLoading {
                ProgressView("Opening profile…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Profile unavailable",
                    systemImage: "person.crop.circle.badge.exclamationmark",
                    description: Text(errorMessage ?? "This profile may be private or no longer available.")
                )
            }
        }
        .background(Color.creamWhite)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: source) { await loadInitial() }
        .onChange(of: authModel.profile) { _, updatedProfile in
            guard showsOwnerControls,
                  let updatedProfile,
                  let current = projection,
                  current.profile.id == updatedProfile.id else { return }
            projection = SharedProfileProjection(
                profile: updatedProfile,
                friendshipState: current.friendshipState,
                stats: current.stats,
                highlight: current.highlight,
                favoriteSpots: current.favoriteSpots,
                topCafes: current.topCafes,
                tastePassportVisible: current.tastePassportVisible,
                tastePassport: current.tastePassport,
                viewerProjection: current.viewerProjection,
                profileContractVersion: current.profileContractVersion
            )
        }
        .navigationDestination(
            isPresented: Binding(
                get: { selectedVisit != nil },
                set: { if !$0 { selectedVisit = nil } }
            )
        ) {
            if let selectedVisit {
                RemoteVisitDetailView(
                    visitId: selectedVisit.id,
                    initialSummary: selectedVisit,
                    currentUserId: authModel.authenticatedUser?.id,
                    dataManager: dataManager
                )
            }
        }
        .sheet(item: $profileSharePresentation) { presentation in
            ProfileShareHubView(
                content: presentation.content,
                publicURL: presentation.publicURL
            )
        }
        .sheet(isPresented: $showsEveryonePreview) {
            if let ownerID = projection?.profile.id {
                NavigationStack {
                    SharedProfileView(
                        source: .user(ownerID, asEveryone: true),
                        dataManager: dataManager,
                        navigationTitle: "Preview as Everyone"
                    )
                    .environmentObject(authModel)
                    .toolbar {
                        MugshotToolbarAction(placement: .confirmationAction) {
                            Button("Done") { showsEveryonePreview = false }
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedCafe) { cafe in
            CafeDetailView(cafe: cafe, dataManager: dataManager, initialDetent: .medium)
                .environmentObject(authModel)
        }
        .sheet(isPresented: $showsFriends) {
            if let projection {
                SharedProfileFriendsView(profile: projection.profile, dataManager: dataManager)
                    .environmentObject(authModel)
            }
        }
        .sheet(isPresented: $showsFavoriteEditor) {
            if let projection {
                ProfileFavoriteSpotsEditor(
                    spots: projection.favoriteSpots,
                    dataManager: dataManager
                ) { updated in
                    self.projection = SharedProfileProjection(
                        profile: projection.profile,
                        friendshipState: projection.friendshipState,
                        stats: projection.stats,
                        favoriteSpots: updated,
                        topCafes: projection.topCafes,
                        tastePassportVisible: projection.tastePassportVisible,
                        tastePassport: projection.tastePassport,
                        viewerProjection: projection.viewerProjection,
                        profileContractVersion: projection.profileContractVersion
                    )
                }
                .environmentObject(authModel)
                .modifier(MugshotDebugDynamicTypeModifier())
            }
        }
    }

    private func profileBody(_ projection: SharedProfileProjection) -> some View {
        ScrollView {
            // This fixed-size shell stays eager while the post and cafe grids
            // below remain lazy. A LazyVStack wrapping a LazyVGrid can make the
            // outer scroll view repeatedly revise its content height as grid
            // rows are recycled, which presents as an up/down scroll loop.
            VStack(alignment: .leading, spacing: 0) {
                editorialHeader(projection)

                if let supplementaryContent {
                    supplementaryContent
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                }

                if showsOwnerControls {
                    ownerActions
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                }

                favoriteSpotsSection(projection)
                    .padding(.top, 18)

                profileTabRail
                    .padding(.top, 14)

                if showsOwnerControls {
                    if let hiddenProfileSip {
                        HStack(spacing: 12) {
                            Text("Hidden from your profile only.")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                Task { await setProfileHidden(hiddenProfileSip, hidden: false) }
                            } label: {
                                Text("Undo")
                                    .font(.body.weight(.semibold))
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .foregroundStyle(Color.mugshotSageText)
                            .disabled(profileActionBusy)
                        }
                        .padding(.horizontal, 18)
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Color.espressoBrown)
                            .padding(18)
                    }
                }
                tabContent(projection)
                if isLoadingMore {
                    ProgressView("Loading more…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
            .padding(.bottom, 42)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("profile.editorialAtlas")
    }

    private func editorialHeader(_ projection: SharedProfileProjection) -> some View {
        let profile = projection.profile
        let separatesStats = textSize >= .xxLarge
        return VStack(alignment: .leading, spacing: 0) {
            MugshotProfileBanner(imageURL: profile.bannerURL, height: MugshotProfileBanner.compactHeight)
                .accessibilityHidden(true)

            HStack(alignment: .bottom, spacing: 12) {
                MugshotAvatar(name: profile.displayName, size: 88, imageURL: profile.avatarURL)
                    .overlay(Circle().stroke(Color.creamWhite, lineWidth: 4))
                    .accessibilityHidden(true)

                if !separatesStats { statisticsDock(projection.stats) }
            }
            .padding(.horizontal, 18)
            .padding(.top, -39)

            VStack(alignment: .leading, spacing: 7) {
                Text(profile.displayName)
                    .mugshotDisplay(size: 30)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                MugshotHandleText(username: profile.username)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.roastBrown)
                if let bio = profile.bio?.remoteTrimmedNonEmpty {
                    Text(bio)
                        .font(.body)
                        .foregroundStyle(Color.espressoBrown)
                }
                profileDetailRail(profile)
                if separatesStats { statisticsDock(projection.stats) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
    }

    private func statisticsDock(_ stats: SharedProfileStats) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            statButton("Friends", value: stats.friends) { showsFriends = true }
            statButton("Sips", value: stats.sips) {
                withAnimation(tabAnimation) { selectedTab = .mugshots }
            }
            statButton("Cafes", value: stats.cafes) {
                withAnimation(tabAnimation) { selectedTab = .cafes }
            }
        }
        .padding(6)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .accessibilityIdentifier("profile.statisticsDock")
    }

    private func statButton(_ title: String, value: Int, action: @escaping () -> Void) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
            : AnyLayout(VStackLayout(spacing: 2))
        return Button(action: action) {
            layout {
                Text("\(value)")
                    .font(.system(.headline, design: .serif))
                    .monospacedDigit()
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.roastBrown)
            }
            .foregroundStyle(Color.espressoBrown)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44,
                   alignment: textSize.isAccessibilitySize ? .leading : .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(value) \(title)")
    }

    @ViewBuilder
    private func profileDetailRail(_ profile: SupabaseUserProfile) -> some View {
        let instagramURL = InstagramProfileHandle.profileURL(for: profile.instagramHandle)
        let website = normalizedURL(profile.websiteURL)
        let location = profile.location?.remoteTrimmedNonEmpty
        let drink = profile.favoriteDrink?.remoteTrimmedNonEmpty
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        if location != nil || drink != nil {
            layout {
                if let location { Label(location, systemImage: "mappin.and.ellipse") }
                if let drink { Label(drink, systemImage: "cup.and.saucer.fill") }
            }
            .font(.subheadline)
            .foregroundStyle(Color.roastBrown)
        }
        if instagramURL != nil || website != nil {
            layout {
                if let instagramURL {
                    Link(destination: instagramURL) {
                        Label("Instagram", systemImage: "camera")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
                if let website {
                    Link(destination: website) {
                        Label("Website", systemImage: "globe")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.mugshotSageText)
        }
    }

    private var ownerActions: some View {
        HStack(spacing: 10) {
            Button { onEditProfile?() } label: {
                Label("Edit profile", systemImage: "pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())

            Menu {
                Button("Share profile", systemImage: "square.and.arrow.up") {
                    Task { await shareProfile() }
                }
                .disabled(isPreparingProfileShare)
                Button("Preview as Everyone", systemImage: "eye") { showsEveryonePreview = true }
                Button("Settings", systemImage: "gearshape") { onOpenSettings?() }
            } label: {
                Group {
                    if isPreparingProfileShare {
                        ProgressView().accessibilityLabel("Preparing profile")
                    } else {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .bold))
                    }
                }
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
                    .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.mugshotLine, lineWidth: 1)
                    }
            }
            .foregroundStyle(Color.espressoBrown)
            .accessibilityLabel("More profile actions")
        }
    }

    @ViewBuilder
    private func favoriteSpotsSection(_ projection: SharedProfileProjection) -> some View {
        if showsOwnerControls || !projection.favoriteSpots.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                let titleLayout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 12))
                titleLayout {
                    Text("Favorite Spots")
                        .mugshotDisplay(size: 22)
                        .foregroundStyle(Color.espressoBrown)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    if showsOwnerControls {
                        Button { showsFavoriteEditor = true } label: {
                            Text(projection.favoriteSpots.isEmpty ? "Add" : "Edit")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.mugshotSageText)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the editor for favorite cafes on your public profile")
                    }
                }

                if projection.favoriteSpots.isEmpty {
                    Button { showsFavoriteEditor = true } label: {
                        Label("Name the cafes you keep coming back to", systemImage: "plus.circle.fill")
                            .font(.body)
                            .foregroundStyle(Color.espressoBrown)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    let spotsLayout = textSize > .large
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                    spotsLayout {
                        ForEach(projection.favoriteSpots) { spot in
                            favoriteSpotLabel(spot)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func favoriteSpotLabel(_ spot: SharedProfileFavoriteSpot) -> some View {
        Button { selectedCafe = spot.localCafe } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(spot.descriptor)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                Text(spot.name)
                    .font(.system(.subheadline, design: .serif).weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spot.name), \(spot.descriptor)")
    }

    private var profileTabRail: some View {
        HStack(spacing: 0) {
            ForEach(SharedProfileTab.allCases) { tab in
                Button {
                    withAnimation(tabAnimation) { selectedTab = tab }
                } label: {
                    VStack(spacing: 9) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 19, weight: selectedTab == tab ? .semibold : .regular))
                        Capsule()
                            .fill(selectedTab == tab ? Color.mugshotSageText : .clear)
                            .frame(height: 3)
                    }
                    .foregroundStyle(selectedTab == tab ? Color.mugshotSageText : Color.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.accessibilityTitle)
                .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .background(Color.foamWhite)
        .overlay(alignment: .top) { Divider() }
        .accessibilityIdentifier("profile.tabRail")
    }

    @ViewBuilder
    private func tabContent(_ projection: SharedProfileProjection) -> some View {
        if isLoading && (selectedTab == .tagged && taggedSips.isEmpty
            || (selectedTab == .cafes || selectedTab == .map) && cafes.isEmpty) {
            ProgressView(selectedTab == .tagged ? "Checking tags…" : "Finding cafes…")
                .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            selectedContent(projection)
        }
    }

    @ViewBuilder
    private func selectedContent(_ projection: SharedProfileProjection) -> some View {
        switch selectedTab {
        case .mugshots:
            mugshotGrid(sips, profile: projection.profile, emptyTitle: "No profile Mugshots yet", isTagged: false)
        case .cafes:
            cafeGrid
        case .map:
            ProfileExplorationMap(
                cafes: cafes,
                onCafeTap: { selectedCafe = $0 }
            )
            .padding(.horizontal, 18)
            .padding(.top, 16)
        case .tagged:
            mugshotGrid(
                taggedSips,
                profile: projection.profile,
                emptyTitle: "No profile tags yet",
                isTagged: true
            )
        }
    }

    @ViewBuilder
    private func mugshotGrid(
        _ visits: [PublicProfileVisit],
        profile: SupabaseUserProfile,
        emptyTitle: String,
        isTagged: Bool
    ) -> some View {
        if visits.isEmpty && !isLoading {
            ContentUnavailableView(
                emptyTitle,
                systemImage: isTagged ? "person.crop.rectangle" : "photo.on.rectangle.angled",
                description: Text("Friends and Everyone Mugshots can appear here. Private Mugshots never do.")
            )
            .frame(maxWidth: .infinity, minHeight: 280)
        } else {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: textSize.isAccessibilitySize ? 2 : 3),
                spacing: 1
            ) {
                ForEach(visits) { sip in
                    GeometryReader { cell in
                        ZStack(alignment: .topTrailing) {
                            Button {
                                selectedVisit = sip.summary(profile: profile)
                            } label: {
                                profilePhoto(sip)
                                    .frame(width: cell.size.width, height: cell.size.height)
                                    .clipped()
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open \(sip.drinkDisplayName)")
                            .accessibilityValue(sip.cafeName?.remoteTrimmedNonEmpty ?? "")
                            .contextMenu {
                                if showsOwnerControls, authModel.authenticatedUser?.id == profile.id {
                                    Button {
                                        Task { await setProfileHidden(sip, hidden: true) }
                                    } label: {
                                        Label("Hide from my profile", systemImage: "eye.slash")
                                    }
                                    .disabled(profileActionBusy)
                                    Text("Only hides from your profile. Other profiles and feeds are unchanged.")
                                    if isTagged {
                                        Button("Remove my tag", role: .destructive) {
                                            Task { await removeTag(from: sip) }
                                        }
                                        .disabled(profileActionBusy)
                                    }
                                }
                            }
                        }
                        .onAppear {
                            if !isTagged, sip.id == sips.last?.id { Task { await loadMore() } }
                            if isTagged, sip.id == taggedSips.last?.id { Task { await loadMoreTagged() } }
                        }
                    }
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                }
            }
        }
    }

    @ViewBuilder
    private func profilePhoto(_ sip: PublicProfileVisit) -> some View {
        if let photo = sip.posterPhotoURL?.remoteTrimmedNonEmpty
            ?? sip.photoURLs?.first?.remoteTrimmedNonEmpty {
            RemotePhotoImageView(urlString: photo, placeholderSystemName: "cup.and.saucer.fill", contentMode: .fill)
        } else {
            VStack(spacing: 0) {
                MugsyPhotoPlaceholderView(
                    scene: MugsySceneResolver.scene(for: .journalMemory, stableID: sip.id.uuidString),
                    style: .thumbnail,
                    photoDescription: "No Mugshot photo"
                )
                .clipped()
                Text(sip.drinkDisplayName)
                    .font(.system(.footnote, design: .serif).weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(6)
                    .frame(maxWidth: .infinity)
                    .background(Color.foamWhite)
            }
        }
    }

    private var cafeGrid: some View {
        Group {
            if cafes.isEmpty && !isLoading {
                ContentUnavailableView(
                    "No public cafes yet",
                    systemImage: "storefront",
                    description: Text("Cafes from profile-visible Mugshots appear here. Private Mugshots never do.")
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                let columns = Array(
                    repeating: GridItem(.flexible(), spacing: 14, alignment: .topLeading),
                    count: textSize >= .xxLarge ? 1 : 2
                )
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(cafes) { cafe in
                        Button { selectedCafe = cafe.localCafe } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Color.sandBeige
                                    .aspectRatio(4.0 / 3.0, contentMode: .fit)
                                    .overlay {
                                        RemotePhotoImageView(
                                            urlString: cafe.coverPhotoURL,
                                            placeholderSystemName: "storefront.fill",
                                            contentMode: .fill
                                        )
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                                    .accessibilityHidden(true)

                                Text(cafe.name)
                                    .font(.system(.body, design: .serif).weight(.semibold))
                                    .foregroundStyle(Color.espressoBrown)
                                let city = cafe.city?.remoteTrimmedNonEmpty ?? "Cafe"
                                Text("\(city) · \(cafe.sipCount) sip\(cafe.sipCount == 1 ? "" : "s")")
                                    .font(.footnote)
                                    .foregroundStyle(Color.roastBrown)
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
            }
        }
    }

    @MainActor
    private func loadInitial() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if let previewFixture {
            projection = previewFixture.projection
            sips = previewFixture.sips
            cafes = previewFixture.cafes
            taggedSips = previewFixture.taggedSips
            canLoadMore = false
            canLoadMoreTagged = false
            return
        }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            let loadedProjection: SharedProfileProjection?
            let loadedSips: [PublicProfileVisit]
            switch source {
            case .user(let userID, _):
                async let profileRequest = service.projection(userID: userID, asEveryone: true)
                async let sipsRequest = service.publicSips(userID: userID)
                (loadedProjection, loadedSips) = try await (profileRequest, sipsRequest)
            case .share(let slug):
                async let profileRequest = service.sharedProjection(slug: slug)
                async let sipsRequest = service.sharedSips(slug: slug)
                (loadedProjection, loadedSips) = try await (profileRequest, sipsRequest)
            }
            guard let loadedProjection else {
                projection = nil
                sips = []
                return
            }

            try Task.checkCancellation()
            // Show the authorized profile and first page immediately; secondary
            // cafe/tag sections should not gate the first useful content.
            projection = loadedProjection
            sips = loadedSips.filter(\.isPublishedOnProfile)
            canLoadMore = loadedSips.count == 24

            switch source {
            case .user(let userID, _):
                do {
                    cafes = try await service.publicCafes(userID: userID)
                } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
                    cafes = Self.deriveCafes(from: sips)
                }
                do {
                    taggedSips = try await service.publicTaggedSips(userID: userID)
                    canLoadMoreTagged = taggedSips.count == 24
                } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
                    taggedSips = []
                    canLoadMoreTagged = false
                }
            case .share(let slug):
                do {
                    cafes = try await service.sharedCafes(slug: slug)
                } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
                    cafes = Self.deriveCafes(from: sips)
                }
                do {
                    taggedSips = try await service.sharedTaggedSips(slug: slug)
                    canLoadMoreTagged = taggedSips.count == 24
                } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
                    taggedSips = []
                    canLoadMoreTagged = false
                }
            }
            if loadedProjection.profileContractVersion >= 4 {
                projection = loadedProjection
            } else {
                projection = SharedProfileProjection(
                    profile: loadedProjection.profile,
                    friendshipState: loadedProjection.friendshipState,
                    stats: SharedProfileStats(
                        friends: loadedProjection.stats.friends,
                        sips: sips.count,
                        cafes: cafes.count
                    ),
                    favoriteSpots: [],
                    topCafes: loadedProjection.topCafes,
                    tastePassportVisible: loadedProjection.tastePassportVisible,
                    tastePassport: loadedProjection.tastePassport,
                    viewerProjection: loadedProjection.viewerProjection,
                    profileContractVersion: loadedProjection.profileContractVersion
                )
            }
        } catch is CancellationError {
            return
        } catch {
            projection = nil
            sips = []
            cafes = []
            taggedSips = []
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    @MainActor
    private func loadMore() async {
        guard canLoadMore, !isLoadingMore, let projection, let last = sips.last else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            let page: [PublicProfileVisit]
            switch source {
            case .user:
                page = try await service.publicSips(
                    userID: projection.profile.id,
                    afterCreatedAt: last.createdAt,
                    afterID: last.id
                )
            case .share(let slug):
                page = try await service.sharedSips(
                    slug: slug,
                    afterCreatedAt: last.createdAt,
                    afterID: last.id
                )
            }
            let existing = Set(sips.map(\.id))
            sips.append(contentsOf: page.filter { !existing.contains($0.id) && $0.isPublishedOnProfile })
            canLoadMore = page.count == 24
        } catch {
            canLoadMore = false
        }
    }

    @MainActor
    private func loadMoreTagged() async {
        guard canLoadMoreTagged,
              !isLoadingMore,
              let projection,
              let last = taggedSips.last else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            let page: [PublicProfileVisit]
            switch source {
            case .user:
                page = try await service.publicTaggedSips(
                    userID: projection.profile.id,
                    afterCreatedAt: last.createdAt,
                    afterID: last.id
                )
            case .share(let slug):
                page = try await service.sharedTaggedSips(
                    slug: slug,
                    afterCreatedAt: last.createdAt,
                    afterID: last.id
                )
            }
            let existing = Set(taggedSips.map(\.id))
            taggedSips.append(contentsOf: page.filter { !existing.contains($0.id) && $0.isPublishedOnProfile })
            canLoadMoreTagged = page.count == 24
        } catch {
            canLoadMoreTagged = false
        }
    }

    @MainActor
    private func shareProfile() async {
        guard !isPreparingProfileShare, projection != nil else { return }
        isPreparingProfileShare = true
        defer { isPreparingProfileShare = false }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            guard let publicURL = try await service.createOwnerShareURL() else {
                errorMessage = "Mugshot couldn’t create a profile link."
                return
            }

            guard let route = MugshotProfileSharedLinkRoute.resolve(publicURL),
                  let publicProjection = try await service.sharedProjection(slug: route.slug) else {
                errorMessage = "Mugshot couldn’t load the public profile for sharing."
                return
            }
            let publicSips = try await service.sharedSips(slug: route.slug)

            profileSharePresentation = ProfileSharePresentation(
                content: ProfileShareContent(
                    projection: publicProjection,
                    sips: publicSips
                ),
                publicURL: publicURL
            )
        } catch {
            errorMessage = "Mugshot couldn’t create a profile link."
        }
    }

    @MainActor
    private func setProfileHidden(_ sip: PublicProfileVisit, hidden: Bool) async {
        guard !profileActionBusy, showsOwnerControls,
              let accountID = authModel.authenticatedUser?.id,
              projection?.profile.id == accountID else { return }
        profileActionBusy = true
        defer { profileActionBusy = false }
        do {
            let service = SharedProfileService(client: try SupabaseClientProvider.shared.client())
            _ = try await service.setTaggedPostHidden(visitID: sip.id, hidden: hidden)
            guard authModel.authenticatedUser?.id == accountID else { return }
            errorMessage = nil
            if hidden {
                sips.removeAll { $0.id == sip.id }
                taggedSips.removeAll { $0.id == sip.id }
                hiddenProfileSip = sip
            } else {
                hiddenProfileSip = nil
                await loadInitial()
            }
        } catch {
            guard authModel.authenticatedUser?.id == accountID else { return }
            errorMessage = "Mugshot couldn’t update your profile. Please try again."
        }
    }

    @MainActor
    private func removeTag(from sip: PublicProfileVisit) async {
        guard let accountID = authModel.authenticatedUser?.id else { return }
        do {
            let client = try SupabaseClientProvider.shared.client()
            _ = try await ActivityService(client: client).removeTag(visitID: sip.id, accountID: accountID)
            taggedSips.removeAll { $0.id == sip.id }
        } catch {
            errorMessage = "Mugshot couldn’t remove your tag."
        }
    }

    private func normalizedURL(_ value: String?) -> URL? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        let candidate = value.lowercased().hasPrefix("http") ? value : "https://\(value)"
        guard let url = URL(string: candidate), ["https", "http"].contains(url.scheme) else { return nil }
        return url
    }

    static func deriveCafes(from visits: [PublicProfileVisit]) -> [SharedProfilePublicCafe] {
        let publicVisits = visits.filter(\.isPublishedOnProfile).filter { $0.journalContext == .cafe }
        let grouped = Dictionary(grouping: publicVisits) { visit in
            visit.identityKey?.remoteTrimmedNonEmpty ?? visit.cafeID?.uuidString ?? visit.id.uuidString
        }
        return grouped.compactMap { _, group in
            guard let latest = group.sorted(by: { $0.createdAt > $1.createdAt }).first,
                  let cafeID = latest.cafeID,
                  let name = latest.cafeName else { return nil }
            let rated = group.map(\.overallScore).filter { $0 > 0 && $0.isFinite }
            return SharedProfilePublicCafe(
                id: cafeID,
                name: name,
                city: latest.cafeCity,
                address: nil,
                latitude: latest.latitude,
                longitude: latest.longitude,
                identityKey: latest.identityKey,
                score: rated.isEmpty ? 0 : rated.reduce(0, +) / Double(rated.count),
                evidenceCount: rated.count,
                sipCount: group.count,
                coverPhotoURL: group.lazy.compactMap {
                    $0.posterPhotoURL?.remoteTrimmedNonEmpty ?? $0.photoURLs?.first?.remoteTrimmedNonEmpty
                }.first
            )
        }
        .sorted {
            if $0.sipCount == $1.sipCount { return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return $0.sipCount > $1.sipCount
        }
    }
}

private struct ProfileExplorationMap: View {
    let cafes: [SharedProfilePublicCafe]
    let onCafeTap: (Cafe) -> Void

    @StateObject private var locationManager = LocationManager()
    @State private var trackingMode: MKUserTrackingMode = .none
    @State private var region: MKCoordinateRegion

    init(
        cafes: [SharedProfilePublicCafe],
        onCafeTap: @escaping (Cafe) -> Void
    ) {
        self.cafes = cafes
        self.onCafeTap = onCafeTap
        let coordinates = cafes.compactMap(\.localCafe.location)
        _region = State(initialValue: Self.fittedRegion(coordinates))
    }

    private var localCafes: [Cafe] { cafes.compactMap { $0.localCafe.location == nil ? nil : $0.localCafe } }

    private var scores: [UUID: MapPinScore] {
        Dictionary(uniqueKeysWithValues: cafes.compactMap { cafe in
            guard cafe.score > 0 else { return nil }
            return (
                cafe.id,
                MapPinScore(
                    value: cafe.score,
                    source: .sip,
                    audience: .personal,
                    ratedCafeSessionCount: 0,
                    physicalSessionCount: cafe.evidenceCount,
                    sipCount: cafe.sipCount,
                    contributorCount: 1,
                    relationshipStage: .unrated
                )
            )
        })
    }

    var body: some View {
        Group {
            if localCafes.isEmpty {
                ContentUnavailableView(
                    "No explored cafes yet",
                    systemImage: "map",
                    description: Text("Profile-visible cafe Mugshots will build this map.")
                )
                .frame(maxWidth: .infinity, minHeight: 360)
            } else {
                ZStack(alignment: .bottomTrailing) {
                    MapViewRepresentable(
                        region: $region,
                        cafes: localCafes,
                        highlightedCafe: nil,
                        friendCounts: [:],
                        pinScores: scores,
                        placeNames: [:],
                        showsFriendContext: false,
                        presentationMode: .profilePins,
                        showsUserLocation: true,
                        trackingMode: $trackingMode,
                        onCafeTap: onCafeTap,
                        onClusterListRequested: { _ in }
                    )

                    VStack(alignment: .trailing, spacing: 12) {
                        Text("\(cafes.count) cafe\(cafes.count == 1 ? "" : "s")")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.small))

                        MyLocationButton(
                            locationManager: locationManager,
                            region: $region,
                            trackingMode: $trackingMode
                        )
                    }
                    .padding(14)
                }
                .frame(height: 470)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private static func fittedRegion(_ coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
                span: MKCoordinateSpan(latitudeDelta: 35, longitudeDelta: 55)
            )
        }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let minLat = latitudes.min() ?? first.latitude
        let maxLat = latitudes.max() ?? first.latitude
        let minLon = longitudes.min() ?? first.longitude
        let maxLon = longitudes.max() ?? first.longitude
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.05, (maxLat - minLat) * 1.45),
                longitudeDelta: max(0.05, (maxLon - minLon) * 1.45)
            )
        )
    }
}

private struct SharedProfileFriendsView: View {
    let profile: SupabaseUserProfile
    @ObservedObject var dataManager: DataManager
    @Environment(\.dismiss) private var dismiss
    @State private var friends: [SharedProfileFriend] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading friends…")
                } else if let errorMessage {
                    ContentUnavailableView("Friends unavailable", systemImage: "person.2.slash", description: Text(errorMessage))
                } else if friends.isEmpty {
                    ContentUnavailableView("No friends yet", systemImage: "person.2")
                } else {
                    List(friends) { friend in
                        NavigationLink {
                            PublicProfileView(
                                route: PeopleProfileRoute(
                                    id: friend.userID,
                                    displayName: friend.displayName,
                                    username: friend.username,
                                    relationshipID: friend.relationshipID,
                                    state: friend.friendshipState
                                ),
                                dataManager: dataManager,
                                onRelationshipChanged: { await load() }
                            )
                        } label: {
                            HStack(spacing: 12) {
                                MugshotAvatar(name: friend.displayName, size: 44, imageURL: friend.avatarURL)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(friend.displayName).fontWeight(.semibold)
                                    MugshotHandleText(username: friend.username).font(.caption).foregroundStyle(Color.secondaryText)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(Color.creamWhite)
            .navigationTitle("\(profile.displayName)’s friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { MugshotToolbarAction(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            friends = try await SharedProfileService(
                client: try SupabaseClientProvider.shared.client()
            ).friends(userID: profile.id)
            errorMessage = nil
        } catch {
            errorMessage = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }
}
