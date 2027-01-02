//
//  MapTabView.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI
import MapKit
import CoreLocation

enum MapDiscoveryRadius {
    static let miles: ClosedRange<Double> = 0...50

    static func kilometers(forMiles miles: Double) -> Double {
        max(miles, 1) * 1.609_344
    }
}

enum MapDiscoveryScope: String, CaseIterable, Identifiable {
    case forYou = "For You"
    case all = "All"
    case wantToTry = "Want to Try"
    case favorites = "Favorites"
    case visited = "Visited"
    case friends = "Friends"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "map.fill"
        case .forYou: return "sparkles"
        case .favorites: return "heart.fill"
        case .wantToTry: return "bookmark.fill"
        case .visited: return "cup.and.saucer.fill"
        case .friends: return "person.2.fill"
        }
    }

    var explanation: String {
        switch self {
        case .all: return "Search this area for cafes and coffee shops. See them together with your pins."
        case .forYou: return "Nearby cafes ranked with your saves, friends, and Mugshots"
        case .favorites: return "Only cafes you marked as favorites"
        case .wantToTry: return "Only cafes you saved to try later"
        case .visited: return "Only cafes where you logged a sip"
        case .friends: return "Only cafes where friends shared a sip"
        }
    }

    func sections(isAuthenticated: Bool) -> [DiscoverySection] {
        switch self {
        case .all:
            return isAuthenticated
                ? [.nearby, .lovedByFriends, .trending]
                : [.nearby, .trending]
        case .favorites, .wantToTry, .visited:
            return []
        case .friends: return isAuthenticated ? [.lovedByFriends] : []
        case .forYou:
            return isAuthenticated
                ? [.nearby, .lovedByFriends, .trending]
                : [.nearby, .trending]
        }
    }

    static func available(isAuthenticated: Bool) -> [MapDiscoveryScope] {
        var scopes: [MapDiscoveryScope] = isAuthenticated
            ? [.visited, .favorites, .wantToTry, .friends, .all]
            : [.visited, .favorites, .wantToTry, .all]
        if DiscoveryFeatureFlags.isEnabled(.mapDiscovery) {
            scopes.append(.forYou)
        }
        return scopes
    }
}

enum MapDiscoveryEligibility {
    static func isNetNew(
        isVisited: Bool,
        isSaved: Bool,
        isInPersonalJournal: Bool
    ) -> Bool {
        !isVisited && !isSaved && !isInPersonalJournal
    }

    static func isNetNew(
        _ cafe: DiscoveryCafe,
        excluding personalJournalCafeIDs: Set<UUID>
    ) -> Bool {
        isNetNew(
            isVisited: cafe.isVisited,
            isSaved: cafe.isSaved,
            isInPersonalJournal: personalJournalCafeIDs.contains(cafe.id)
        )
    }

    static func personalJournalCafeIDs(in cafes: [Cafe]) -> Set<UUID> {
        Set(cafes.compactMap { cafe in
            guard cafe.visitCount > 0 || cafe.isFavorite || cafe.wantToTry else { return nil }
            return cafe.remoteCafeId ?? cafe.id
        })
    }
}

#if DEBUG
/// A live camera-only QA sheet. No fixture pins or simulated device location.
struct DebugCafeArea: View {
    let region: MKCoordinateRegion
    @ObservedObject var dataManager: DataManager
    @StateObject private var coordinator = TabCoordinator(selectedTab: .map)
    @StateObject private var location = LocationManager(locationManager: PassiveLocation())
    @Environment(\.dismiss) private var dismiss

    private final class PassiveLocation: MugshotLocationManaging {
        weak var delegate: (any CLLocationManagerDelegate)?
        var desiredAccuracy: CLLocationAccuracy = 0
        var distanceFilter: CLLocationDistance = 0
        let authorizationStatus = CLAuthorizationStatus.notDetermined
        func requestWhenInUseAuthorization() {}
        func requestLocation() {}
        func startUpdatingLocation() {}
        func stopUpdatingLocation() {}
    }

    static let requested = parse(ProcessInfo.processInfo.arguments)

    static func parse(_ arguments: [String]) -> MKCoordinateRegion? {
        let prefix = "--debug-cafe-area="
        let inputs = arguments.filter { $0.hasPrefix(prefix) }
        guard inputs.count == 1 else { return nil }
        let parts = inputs[0].dropFirst(prefix.count).split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 3, let lat = Double(parts[0]), let lon = Double(parts[1]),
              let span = Double(parts[2]), (-90...90).contains(lat), (-180...180).contains(lon),
              (0.001...1).contains(span), abs(lat) + span / 2 <= 90 else { return nil }
        return .init(center: .init(latitude: lat, longitude: lon),
                     span: .init(latitudeDelta: span, longitudeDelta: span))
    }

    var body: some View {
        NavigationStack {
            MapTabView(dataManager: dataManager, locationManager: location, dockHeight: 0,
                       hidesUserLocation: true, debugArea: region)
                .environmentObject(coordinator)
                .environment(\.isMugshotTabActive, true)
                .navigationTitle("Cafe map")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .tint(.mugshotSageText)
    }
}
#endif

struct MapTabView: View {
    @ObservedObject var dataManager: DataManager
    @ObservedObject var locationManager: LocationManager
    let dockHeight: CGFloat
    var hidesUserLocation = false
    var onLogVisitRequested: ((Cafe) -> Void)? = nil
    var onAuthenticationRequired: ((_ title: String, _ message: String) -> Void)? = nil
    @State private var lastMapLoad: Date?
    @State private var lastMapSignature = ""
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var widthClass
    private var reduceMotion: Bool { motionOverride ?? systemReduceMotion }
    @EnvironmentObject private var authModel: AppAuthModel
    @EnvironmentObject private var tabCoordinator: TabCoordinator
    @StateObject private var searchService = MapSearchService()
    @StateObject private var appleCafeDiscovery = AppleCafeDiscoveryService()
    @StateObject private var areaSearch = MapAreaCafeSearch()
    @State private var areaRefresh = 0
    
    @State private var region: MKCoordinateRegion?
    @State private var selectedCafe: Cafe?
    @State private var showCafeDetail = false
    @State private var savedOverviewRegion: MKCoordinateRegion?
    @State private var isSearchActive = false
    @State private var searchText = ""
    @FocusState private var isSearchFieldFocused: Bool
    @State private var searchPreviewCafes: [Cafe] = []
    @State private var hasRequestedLocation = false
    @State private var hasInitializedLocation = false
    @State private var showLocationMessage = false
    @State private var remoteStateError: String?
    @State private var showingMapIssue = false
    @State private var remoteMapPins: [RemoteMapPin] = []
    @State private var remoteMapPinUserId: UUID?
    @State private var activeMapLoadID: UUID?
    #if DEBUG
    var debugArea: MKCoordinateRegion? = nil
    @State private var previewScope: MapDiscoveryScope = .all
    @AppStorage("MugshotMap.discoveryScope.v1") private var storedScope: MapDiscoveryScope = .visited
    private var discoveryScope: MapDiscoveryScope {
        get { debugArea == nil ? storedScope : previewScope }
        nonmutating set {
            if debugArea == nil { storedScope = newValue } else { previewScope = newValue }
        }
    }
    #else
    @AppStorage("MugshotMap.discoveryScope.v1") private var discoveryScope: MapDiscoveryScope = .visited
    #endif
    @State private var discoveryRadiusMiles = 10.0
    @State private var discoveryMapCafes: [Cafe] = []
    @State private var discoveryCafesByID: [UUID: DiscoveryCafe] = [:]
    @State private var friendCafeSummariesByID: [UUID: RemoteCafeExperienceSummary] = [:]
    @State private var friendSipSummariesByID: [UUID: RemoteFriendMapSipSummary] = [:]
    @State private var friendPreviewCafe: Cafe?
    @State private var clusterSelection: MapClusterSelection?
    @State private var userTrackingMode: MKUserTrackingMode = .none
    @State private var shouldCenterOnNextLocationUpdate = true
    @State private var forYouRecommendations: [ForYouRecommendation] = []
    @State private var enrichedCandidatesByID: [String: DiscoveryPlaceCandidate] = [:]
    @State private var serverForYouEvidenceByCandidateID: [String: [DiscoveryEvidence]] = [:]
    @State private var selectedRecommendationID: String?
    @State private var selectedWalkingMinutes: Int?
    @State private var forYouListPresentation: ForYouListPresentation?
    @State private var hasPendingAreaSearch = false
    @State private var isPresentingPendingSavedCafe = false
    
    // The deterministic fixture remains city-scale for adaptive-map UI tests.
    // Production never uses this as its unavailable-location fallback.
    private let uiTestingRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
        span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
    )

    private var effectiveRegion: MKCoordinateRegion {
        if let region {
            return region
        }
        #if DEBUG
        if let debugArea { return debugArea }
        #endif
        if MugshotLaunchEnvironment.isUITesting {
            return uiTestingRegion
        }
        return MapInitialCameraPolicy.region(
            knownLocation: locationManager.getCurrentLocation(),
            isLocationAuthorized: locationAccessAuthorized,
            cafeCoordinates: displayedMapCafes.compactMap(\.location)
        )
    }
    
    private var areaRequest: MapAreaCafeSearch.Request? {
        guard tabIsActive, !showsSavedMap, discoveryScope == .all,
              !isSearchActive, searchText.remoteTrimmedNonEmpty == nil,
              !MugshotLaunchEnvironment.isUITesting else { return nil }
        return .init(region: effectiveRegion, refresh: areaRefresh)
    }

    private var scopeSelection: Binding<MapDiscoveryScope> {
        Binding(get: { discoveryScope }, set: { chosen in
            if chosen == .all {
                searchText = ""
                areaRefresh += 1
            }
            discoveryScope = chosen
        })
    }

    var body: some View {
        mapBody
    }

    private var mapBody: some View {
        ZStack {
            // Map with POIs hidden
            MapViewRepresentable(
                region: Binding(
                    get: { effectiveRegion },
                    set: { updatedRegion in
                        region = updatedRegion

                        // A MapKit search should follow the portion of the map
                        // the person is actually looking at, not the last
                        // location that happened to initialize the screen.
                        if isSearchActive,
                           !searchService.isResolvingSelection,
                           !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            searchService.search(query: searchText, region: updatedRegion)
                        }
                    }
                ),
                cafes: displayedMapCafes,
                highlightedCafe: !showsSavedMap && (showCafeDetail || friendPreviewCafe != nil || discoveryScope == .forYou)
                    ? selectedCafe
                    : nil,
                friendCounts: friendCountsByCafeID,
                pinScores: displayedPinScoresByCafeID,
                placeNames: mapPlaceNamesByCafeID,
                showsFriendContext: !showsSavedMap && discoveryScope == .friends,
                scope: showsSavedMap ? .all : discoveryScope,
                showsUserLocation: locationAccessAuthorized && !hidesUserLocation,
                trackingMode: $userTrackingMode,
                onCafeTap: { cafe in
                    handleMapCafeTap(cafe)
                },
                onClusterListRequested: { cafes in
                    clusterSelection = MapClusterSelection(cafes: cafes)
                },
                onUserRegionChange: { updatedRegion in
                    guard !showsSavedMap, discoveryScope == .forYou else { return }
                    hasPendingAreaSearch = appleCafeDiscovery.shouldSearch(updatedRegion)
                }
            )
            .ignoresSafeArea()
            .onAppear {
                // Opening Map never prompts. Existing permission is honored;
                // new permission is requested only from the location control.
                if showsSavedMap { presentSavedMap() }
                else {
                    initializeLocationIfNeeded()
                    presentPendingSavedCafeIfNeeded()
                }
            }
            .onChange(of: locationManager.location) { oldValue, newLocation in
                guard tabIsActive, !MugshotLaunchEnvironment.isUITesting,
                      !showsSavedMap || shouldCenterOnNextLocationUpdate else { return }
                // When we get a location update and we have permission, center the map
                if let location = newLocation {
                    let isAuthorized = locationManager.authorizationStatus == .authorizedWhenInUse || locationManager.authorizationStatus == .authorizedAlways
                    
                    if isAuthorized {
                        // If we haven't initialized yet, or if this is a fresh location update
                        if !hasInitializedLocation
                            || oldValue == nil
                            || shouldCenterOnNextLocationUpdate {
                            hasInitializedLocation = true
                            shouldCenterOnNextLocationUpdate = false
                            withAnimation {
                                region = MKCoordinateRegion(
                                    center: location.coordinate,
                                    span: MapInitialCameraPolicy.nearbySpan
                                )
                            }
                        }
                    }
                }
            }
            .onChange(of: locationManager.authorizationStatus) { oldValue, status in
                guard tabIsActive else { return }
                switch status {
                case .authorizedWhenInUse, .authorizedAlways:
                    showLocationMessage = false
                    guard !showsSavedMap || shouldCenterOnNextLocationUpdate else { return }
                    // Permission granted - start updating location
                    shouldCenterOnNextLocationUpdate = true
                    locationManager.startUpdatingLocation()
                    // Reset initialization flag to allow centering on new location
                    if !hasInitializedLocation {
                        initializeLocationIfNeeded()
                    }
                case .denied, .restricted:
                    shouldCenterOnNextLocationUpdate = false
                    // Permission denied - show message and use fallback
                    showLocationMessage = true
                    locationManager.stopUpdatingLocation()
                    if region == nil {
                        region = effectiveRegion
                    }
                case .notDetermined:
                    // Will request when needed
                    break
                @unknown default:
                    break
                }
            }
            
            if friendPreviewCafe == nil && !showCafeDetail {
                GeometryReader { viewport in
                    VStack(spacing: 8) {
                        discoveryPanel(availableHeight: viewport.size.height)
                            .frame(maxWidth: 484)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        MyLocationButton(
                            locationManager: locationManager,
                            region: Binding(
                                get: { effectiveRegion },
                                set: { region = $0 }
                            ),
                            trackingMode: $userTrackingMode,
                            onRequestLocation: { shouldCenterOnNextLocationUpdate = true },
                            onUseManualSearch: {
                                isSearchActive = true
                                isSearchFieldFocused = true
                            }
                        )
                        #if DEBUG
                        .opacity(debugArea == nil ? 1 : 0)
                        .disabled(debugArea != nil)
                        .accessibilityHidden(debugArea != nil)
                        #endif
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 16)

                        // Lay out both ends together. An independent overlay
                        // can cover a live control without changing its hit test.
                        if !isSearchActive {
                            Spacer(minLength: viewport.size.height < 500 ? 16 : 36)
                            if showsSavedMap {
                                if viewport.size.height >= 550, textSize < .xxLarge, !savedMapCafes.isEmpty {
                                    SavedMapCards(cafes: savedMapCafes, dataManager: dataManager) { cafe in
                                        if let point = cafe.location {
                                            savedOverviewRegion = effectiveRegion
                                            userTrackingMode = .none
                                            region = MKCoordinateRegion(center: point, span: MKCoordinateSpan(
                                                latitudeDelta: 0.014, longitudeDelta: 0.014))
                                        }
                                        handleMapCafeTap(cafe)
                                    }
                                }
                            } else if DiscoveryFeatureFlags.isEnabled(.mapDiscovery), discoveryScope == .forYou {
                                forYouBottomOverlay
                                    .frame(maxWidth: 520, maxHeight: viewport.size.height * 0.46, alignment: .bottom)
                            } else {
                                RatingsLegend(showsFriendContext: discoveryScope == .friends)
                                    .frame(maxHeight: viewport.size.height * 0.24, alignment: .bottom)
                                    .padding(.horizontal)
                                    .transition(.opacity)
                            }
                        }
                    }
                    .padding(.bottom, isSearchActive ? 0 : dockHeight + 10)
                }
                .transition(.opacity)
            }

            if let cafe = friendPreviewCafe,
                      let discoveryCafe = discoveryCafesByID[cafe.id] {
                VStack {
                    Spacer()
                    FriendCafePeekSheet(
                        cafe: cafe,
                        pinScore: friendPinScoresByCafeID[cafe.id],
                        friends: discoveryCafe.friends,
                        onDismiss: {
                            friendPreviewCafe = nil
                            selectedCafe = nil
                        },
                        onRevealCafe: {
                            friendPreviewCafe = nil
                            showCafeDetail = true
                        }
                    )
                }
            }
        }
        .task(id: localAccountScope.defaultsComponent) {
            searchService.activate(scope: localAccountScope)
        }
        .task(id: "\(authModel.authenticatedUser?.id.uuidString ?? "signed-out")-\(dataManager.journalRevision)-\(discoveryScope.rawValue)-\(discoveryRadiusMiles)-\(tabIsActive)-\(showsSavedMap)") {
            await loadRemoteMapPins()
        }
        .task(id: areaRequest) {
            guard !Task.isCancelled else { return }
            guard let request = areaRequest else {
                areaSearch.clear()
                return
            }
            // Pin the initial camera before adding search results so they
            // cannot recursively change the fallback bounds for this query.
            if region == nil, request.canSearch { region = request.region }
            await areaSearch.search(request)
        }
        .task(id: "apple-cafes-\(tabIsActive)-\(showsSavedMap)-\(discoveryScope.rawValue)-\(authModel.authenticatedUser?.id.uuidString ?? "guest")") {
            guard !showsSavedMap, discoveryScope == .forYou, DiscoveryFeatureFlags.isEnabled(.mapDiscovery) else { return }
            await refreshAppleCafeDiscovery()
        }
        .task(id: selectedRecommendationID) {
            await refreshWalkingETA()
        }
        .onChange(of: tabCoordinator.savedMapSelection?.id) { _, id in
            if id != nil { presentSavedMap() }
        }
        .onChange(of: isSearchActive) { _, active in
            if active && showsSavedMap { clearSavedMap() }
        }
        .onChange(of: tabCoordinator.pendingMapCafe?.id) { _, _ in
            presentPendingSavedCafeIfNeeded()
        }
        .onChange(of: discoveryScope) { _, _ in
            if isPresentingPendingSavedCafe {
                rebuildForYouRecommendations()
                return
            }
            friendPreviewCafe = nil
            showCafeDetail = false
            selectedCafe = nil
            selectedRecommendationID = nil
            rebuildForYouRecommendations()
        }
        .onChange(of: dataManager.journalRevision) { _, _ in
            appleCafeDiscovery.refreshLocalState(knownCafes: dataManager.appData.cafes)
            rebuildForYouRecommendations()
        }
        .onChange(of: showCafeDetail) { _, isPresented in
            guard !isPresented else { return }
            if let overview = savedOverviewRegion {
                savedOverviewRegion = nil
                if showsSavedMap { region = overview }
            }
            guard !showsSavedMap, authModel.authenticatedUser != nil else { return }
            Task {
                await loadRemoteMapPins()
            }
        }
        .onReceive(searchService.$searchResults) { items in
            searchPreviewCafes = items.compactMap(Self.searchPreviewCafe(from:))
        }
        .sheet(item: $clusterSelection) { selection in
            MapClusterCafeListSheet(
                cafes: selection.cafes,
                pinScores: pinScoresByCafeID,
                onSelect: { cafe in
                    clusterSelection = nil
                    DispatchQueue.main.async {
                        handleMapCafeTap(cafe)
                    }
                }
            )
        }
        .sheet(item: $forYouListPresentation) { _ in
            ForYouListSheet(
                recommendations: forYouRecommendations,
                isStillLearning: isStillLearningTaste,
                onSelect: { recommendation in
                    selectRecommendation(recommendation)
                }
            )
        }
        .sheet(isPresented: $showCafeDetail) {
            if let cafe = selectedCafe {
                let recommendation = (showsSavedMap ? nil : selectedForYouRecommendation).flatMap {
                    $0.cafe.id == cafe.id ? $0 : nil
                }
                CafeDetailView(
                    cafe: cafe,
                    dataManager: dataManager,
                    initialDetent: widthClass == .compact && textSize < .xxLarge && cafe.location != nil
                        ? .height(258) : .medium,
                    discoveryReason: recommendation?.reason,
                    discoveryEvidence: recommendation?.evidence ?? [],
                    // Saved notes must keep the cafe's original import source.
                    discoverySource: showsSavedMap ? nil : (recommendation == nil ? .appleSearch : .forYou),
                    applePhoneNumber: recommendation?.candidate.phoneNumber,
                    mapPinScore: pinScoresByCafeID[cafe.id],
                    onLogVisitRequested: onLogVisitRequested,
                    onAuthenticationRequired: onAuthenticationRequired
                )
                .accessibilityIdentifier("map.cafeDetail.sheet")
            }
        }
    }

    private var locationAccessAuthorized: Bool {
        locationManager.authorizationStatus == .authorizedWhenInUse
            || locationManager.authorizationStatus == .authorizedAlways
    }

    // Map stays mounted behind the search and the detail sheet. Constrain
    // only the results so the keyboard cannot push Clear into the status bar.
    private func discoveryPanel(availableHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            mapDiscoveryControls(availableHeight: availableHeight)

            if isSearchActive {
                SearchResultsList(
                    searchText: $searchText,
                    searchService: searchService,
                    dataManager: dataManager,
                    region: Binding(
                        get: { effectiveRegion },
                        set: { region = $0 }
                    ),
                    selectedCafe: $selectedCafe,
                    showCafeDetail: $showCafeDetail,
                    isSearchActive: $isSearchActive,
                    isSearchFieldFocused: $isSearchFieldFocused
                )
                .frame(maxHeight: availableHeight * (isSearchFieldFocused ? 0.36 : 0.55))
                .accessibilityIdentifier("map.search.results")
                .transition(.opacity)
            } else if let selection = savedSelection {
                SavedMapBanner(selection: selection, count: savedMapCafes.count, back: {
                    tabCoordinator.selectedTab = .saved
                }, clear: clearSavedMap)
            } else if showLocationMessage || remoteStateError != nil || showsAreaAction || showsAreaNotice {
                // Leave search and location fixed if a third action or a long
                // error needs to scroll. A lone notice uses its own height.
                ViewThatFits(in: .vertical) {
                    mapNotices.fixedSize(horizontal: false, vertical: true)
                    ScrollView { mapNotices }
                }
                .frame(maxHeight: availableHeight * 0.24, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert("Map issue", isPresented: $showingMapIssue, presenting: remoteStateError) { _ in
            Button("Close", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var showsAreaAction: Bool {
        hasPendingAreaSearch
            && DiscoveryFeatureFlags.isEnabled(.mapDiscovery)
            && discoveryScope == .forYou
    }

    private var showsAreaNotice: Bool {
        discoveryScope == .all && areaSearch.status != .idle && areaSearch.status != .ready
    }

    private var areaNotice: some View {
        HStack(spacing: 8) {
            switch areaSearch.status {
            case .searching:
                ProgressView().controlSize(.small)
                Text("Finding cafes in this area…")
            case .zoomIn:
                Label("Zoom in to find cafes", systemImage: "plus.magnifyingglass")
            case .empty:
                Text("No cafes found here. Try moving the map.")
            case .partial, .failed:
                Text(areaSearch.status == .partial ? "Some cafes couldn’t load." : "Couldn’t load cafes in this area.")
                Button("Retry") { areaRefresh += 1 }
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("map.area.retry")
            case .idle, .ready:
                EmptyView()
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Color.espressoBrown)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var mapNotices: some View {
        VStack(spacing: 0) {
            if showsAreaNotice { areaNotice }

            if showLocationMessage {
                LocationBanner()
                    .padding(.horizontal, 16)
                    .transition(.opacity)
            }

            if let remoteStateError {
                HStack(spacing: 8) {
                    if textSize.isAccessibilitySize {
                        Button { showingMapIssue = true } label: {
                            HStack(spacing: 6) {
                                ViewThatFits(in: .horizontal) {
                                    Text("Map issue").fixedSize()
                                    Text("Issue")
                                }
                                .font(.caption2.weight(.semibold))
                                Image(systemName: "info.circle")
                                    .font(.system(size: 17, weight: .semibold))
                                    .accessibilityHidden(true)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Map issue")
                        .accessibilityValue(remoteStateError)
                        .accessibilityHint("Shows the full message")
                        .accessibilityIdentifier("map.error.details")
                    } else {
                        Image(systemName: "exclamationmark.triangle")
                            .accessibilityHidden(true)
                        Text(remoteStateError)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button {
                        Task { await loadRemoteMapPins() }
                    } label: {
                        Text("Retry")
                            .font((textSize.isAccessibilitySize ? Font.caption : .subheadline).weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .fixedSize()
                            .frame(minWidth: 44, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("map.error.retry")
                }
                .foregroundStyle(Color.roastBrown)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }

            if showsAreaAction {
                Button {
                    Task { await refreshAppleCafeDiscovery() }
                } label: {
                    Label("Search this area", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.espressoBrown)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                        .shadow(color: DesignSystem.cardShadow.color, radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .accessibilityIdentifier("map.searchThisArea")
            }
        }
    }

    private func mapDiscoveryControls(availableHeight: CGFloat) -> some View {
        let showsPills = !isSearchActive && !showsSavedMap && textSize < .xxLarge && availableHeight >= 540
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                PlaceSearchBar(focus: $isSearchFieldFocused, hasQuery: !searchText.isEmpty, clearLabel: "Clear search", onClear: {
                    searchText = ""
                    searchService.cancelSearch()
                    isSearchActive = true
                }, floatsOverMap: true) { prompt in
                    TextField("Search places", text: $searchText, prompt: prompt)
                        .accessibilityIdentifier("map.search.query")
                        .onChange(of: searchText) { _, newValue in
                            if newValue.remoteTrimmedNonEmpty != nil {
                                isSearchActive = true
                                searchService.search(query: newValue, region: effectiveRegion)
                            } else {
                                searchService.cancelSearch()
                            }
                        }
                        .onTapGesture {
                            isSearchActive = true
                        }
                        .onSubmit {
                            searchService.search(
                                query: searchText,
                                region: effectiveRegion,
                                immediately: true
                            )
                            isSearchFieldFocused = false
                        }
                }
                .shadow(color: isSearchActive ? .clear : DesignSystem.cardShadow.color, radius: 8, y: 3)

                if isSearchActive {
                    Button {
                        searchText = ""
                        searchService.cancelSearch()
                        isSearchActive = false
                        isSearchFieldFocused = false
                    } label: {
                        Group {
                            if textSize >= .xxLarge {
                                Image(systemName: "xmark")
                                    .font(.system(size: 18, weight: .semibold))
                            } else {
                                Text("Cancel").font(.subheadline.weight(.semibold))
                            }
                        }
                        .frame(minWidth: 44, minHeight: 48)
                        .foregroundStyle(Color.mugshotSageText)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel")
                    .transition(.opacity)
                    .accessibilityIdentifier("map.search.cancel")
                } else {
                    MapDiscoveryScopeMenu(
                        selection: scopeSelection,
                        isAuthenticated: authModel.authenticatedUser != nil,
                        showsPills: showsPills,
                        savedCategory: savedSelection?.category,
                        didChoose: clearSavedMap
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .background(isSearchActive ? Color.creamWhite : .clear)
            .animation(reduceMotion ? nil : DesignSystem.Motion.fast, value: isSearchActive)

            if showsPills {
                MapDiscoveryScopePills(
                    selection: scopeSelection,
                    isAuthenticated: authModel.authenticatedUser != nil,
                    reduceMotion: reduceMotion
                )
            }
        }
        .onChange(of: isSearchFieldFocused) { _, isFocused in
            if isFocused { isSearchActive = true }
        }
        .onAppear {
            if !DiscoveryFeatureFlags.isEnabled(.mapDiscovery), discoveryScope == .forYou {
                discoveryScope = .visited
            }
        }
    }

    private var forYouBottomOverlay: some View {
        VStack(spacing: 8) {
            ViewThatFits(in: .vertical) {
                recommendationPreview
                ScrollView { recommendationPreview }
            }
            seeAllPicks
        }
        .transition(.opacity)
    }

    @ViewBuilder
    private var recommendationPreview: some View {
        if let recommendation = selectedForYouRecommendation {
            ForYouRecommendationCard(
                recommendation: recommendation,
                walkingMinutes: selectedWalkingMinutes,
                onOpen: { openRecommendation(recommendation) },
                onDirections: { openDirections(for: recommendation) },
                onWantToTry: { toggleWantToTry(for: recommendation) }
            )
            .padding(.horizontal, 16)
        } else if appleCafeDiscovery.isLoading {
            ProgressView("Finding nearby cafes…")
                .font(.footnote.weight(.medium))
                .foregroundColor(.secondaryText)
                .padding(.horizontal, 20)
                .frame(minHeight: 52)
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        } else {
            StillLearningDiscoveryView()
                .padding(.horizontal, 16)
        }

    }

    private var seeAllPicks: some View {
        Button {
            forYouListPresentation = ForYouListPresentation()
            MugshotAnalytics.shared.capture(.discovery(
                action: .picksOpened,
                source: .forYou,
                surface: .forYouList,
                rankingVersion: ForYouRankingConfiguration.v1.version,
                cafeID: nil
            ))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet")
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
                Text("See all picks")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.espressoBrown)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(Color.foamWhite, in: Capsule())
            .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(forYouRecommendations.isEmpty)
        .opacity(forYouRecommendations.isEmpty ? 0.55 : 1)
        .accessibilityIdentifier("map.forYou.seeAll")
    }

    private var selectedForYouRecommendation: ForYouRecommendation? {
        if let selectedRecommendationID,
           let selected = forYouRecommendations.first(where: { $0.id == selectedRecommendationID }) {
            return selected
        }
        return forYouRecommendations.first
    }

    private var isStillLearningTaste: Bool {
        ForYouLearningPolicy.isStillLearning(
            mugshotCount: dataManager.appData.visits.filter { $0.context == .cafe }.count
        )
    }

    @MainActor
    private func refreshAppleCafeDiscovery() async {
        guard tabIsActive, !showsSavedMap, discoveryScope == .forYou else { return }
        if MugshotLaunchEnvironment.isUITesting {
            appleCafeDiscovery.refreshLocalState(knownCafes: dataManager.appData.cafes)
            appleCafeDiscovery.markRegionAsSearched(effectiveRegion)
            hasPendingAreaSearch = false
            rebuildForYouRecommendations()
            return
        }
        await appleCafeDiscovery.search(
            region: effectiveRegion,
            knownCafes: dataManager.appData.cafes,
            limit: 100
        )
        guard !Task.isCancelled, tabIsActive, !showsSavedMap, discoveryScope == .forYou else { return }
        hasPendingAreaSearch = false
        rebuildForYouRecommendations()
        await refreshDiscoveryEnrichment()
    }

    @MainActor
    private func rebuildForYouRecommendations() {
        guard !showsSavedMap, discoveryScope == .forYou else { return }
        let sourceCandidates = currentForYouCandidates()

        var evidenceByCandidateID = forYouEvidence(for: sourceCandidates)
        for candidate in sourceCandidates {
            guard let serverEvidence = serverForYouEvidenceByCandidateID[candidate.id] else {
                continue
            }
            var combined = evidenceByCandidateID[candidate.id] ?? []
            for evidence in serverEvidence where !combined.contains(where: {
                $0.kind == evidence.kind
                    && $0.reason == evidence.reason
                    && $0.authorID == evidence.authorID
            }) {
                combined.append(evidence)
            }
            evidenceByCandidateID[candidate.id] = combined
        }

        forYouRecommendations = ForYouRankingService.rank(
            candidates: sourceCandidates,
            evidenceByCandidateID: evidenceByCandidateID,
            userLocation: discoveryRankingLocation,
            limit: 20
        )
        if let selectedRecommendationID,
           forYouRecommendations.contains(where: { $0.id == selectedRecommendationID }) {
            return
        }
        selectedRecommendationID = forYouRecommendations.first?.id
        selectedCafe = forYouRecommendations.first?.cafe
    }

    private func baseForYouCandidates() -> [DiscoveryPlaceCandidate] {
        if appleCafeDiscovery.candidates.isEmpty {
            return dataManager.appData.cafes
                .filter { $0.location != nil }
                .map { DiscoveryPlaceCandidate(cafe: $0) }
        }
        return appleCafeDiscovery.candidates
    }

    private func currentForYouCandidates() -> [DiscoveryPlaceCandidate] {
        baseForYouCandidates().map { candidate in
            guard let enriched = enrichedCandidatesByID[candidate.id] else { return candidate }
            return candidate.applying(
                remoteCafeID: enriched.remoteCafeID,
                isFavorite: enriched.isFavorite,
                isWantToTry: enriched.isWantToTry
            )
        }
    }

    @MainActor
    private func refreshDiscoveryEnrichment() async {
        guard authModel.authenticatedUser != nil else {
            enrichedCandidatesByID = [:]
            serverForYouEvidenceByCandidateID = [:]
            rebuildForYouRecommendations()
            return
        }

        let candidates = baseForYouCandidates()
        let requestedIDs = candidates.map(\.id)
        guard !candidates.isEmpty else {
            enrichedCandidatesByID = [:]
            serverForYouEvidenceByCandidateID = [:]
            return
        }

        do {
            let client = try SupabaseClientProvider.shared.client()
            let snapshot = try await DiscoveryCandidateEnrichmentService(client: client)
                .enrich(candidates)
            guard !Task.isCancelled,
                  baseForYouCandidates().map(\.id) == requestedIDs else { return }
            enrichedCandidatesByID = Dictionary(
                uniqueKeysWithValues: snapshot.candidates.map { ($0.id, $0) }
            )
            serverForYouEvidenceByCandidateID = snapshot.evidenceByCandidateID
            rebuildForYouRecommendations()
        } catch {
            guard !Task.isCancelled else { return }
            // The Map remains useful while the additive RPC rolls out or if
            // enrichment is temporarily unavailable. Never replace honest
            // nearby results with invented evidence.
            enrichedCandidatesByID = [:]
            serverForYouEvidenceByCandidateID = [:]
            rebuildForYouRecommendations()
        }
    }

    private func forYouEvidence(
        for candidates: [DiscoveryPlaceCandidate]
    ) -> [String: [DiscoveryEvidence]] {
        let favoriteDrink = Dictionary(grouping: dataManager.appData.visits, by: \.drinkType)
            .max(by: { $0.value.count < $1.value.count })?
            .key
            .rawValue
            .lowercased()

        return candidates.reduce(into: [:]) { result, candidate in
            var evidence: [DiscoveryEvidence] = []
            if candidate.isWantToTry {
                evidence.append(DiscoveryEvidence(
                    kind: .wantToTry,
                    reason: "Saved in your Want to Try"
                ))
            }

            if let discovery = matchingDiscoveryCafe(for: candidate) {
                if let friend = discovery.friends.first {
                    let topDrink = discovery.topDrinks.first?.name.remoteTrimmedNonEmpty
                    let reason = topDrink.map { "\(friend.displayName) loved the \($0.lowercased())" }
                        ?? "\(friend.displayName) logged a Mugshot here"
                    evidence.append(DiscoveryEvidence(
                        kind: .friendVisit,
                        reason: reason,
                        strength: min(max(friend.averageRating / 5, 0.25), 1),
                        authorID: friend.userID,
                        authorName: friend.displayName
                    ))
                } else if discovery.friendCount > 0 {
                    evidence.append(DiscoveryEvidence(
                        kind: .friendVisit,
                        reason: "\(discovery.friendCount) \(discovery.friendCount == 1 ? "friend was" : "friends were") here",
                        strength: min(Double(discovery.friendCount) / 3, 1)
                    ))
                }

                if let favoriteDrink,
                   let drink = discovery.topDrinks.first(where: {
                       $0.name.lowercased().contains(favoriteDrink)
                           || favoriteDrink.contains($0.name.lowercased())
                   }) {
                    evidence.append(DiscoveryEvidence(
                        kind: .drinkMatch,
                        reason: "Known for \(drink.name.lowercased())",
                        strength: min(Double(drink.count) / 3, 1)
                    ))
                }
            }

            let practicalTags = localPracticalTags(for: candidate.localID)
            if !practicalTags.isEmpty {
                let label = practicalTags.prefix(2)
                    .map { $0.replacingOccurrences(of: "_", with: " ") }
                    .joined(separator: " and ")
                evidence.append(DiscoveryEvidence(
                    kind: .practicalFit,
                    reason: label.prefix(1).uppercased() + label.dropFirst(),
                    strength: 0.8,
                    tags: practicalTags
                ))
            }
            result[candidate.id] = evidence
        }
    }

    private func matchingDiscoveryCafe(for candidate: DiscoveryPlaceCandidate) -> DiscoveryCafe? {
        if let remoteID = candidate.remoteCafeID,
           let exact = discoveryCafesByID[remoteID] {
            return exact
        }
        let candidateLocation = CLLocation(latitude: candidate.latitude, longitude: candidate.longitude)
        return discoveryCafesByID.values.first { cafe in
            guard cafe.name.compare(
                candidate.name,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame else { return false }
            return candidateLocation.distance(from: CLLocation(
                latitude: cafe.latitude,
                longitude: cafe.longitude
            )) <= 100
        }
    }

    private func localPracticalTags(for cafeID: UUID) -> [String] {
        let mappings: [(String, String)] = [
            ("wi-fi", "wifi"), ("wifi", "wifi"), ("outlet", "outlets"),
            ("quiet", "quiet"), ("work", "work_study"), ("study", "work_study"),
            ("table", "table_space"), ("access", "accessible"),
            ("group", "group_friendly"), ("calm", "calm")
        ]
        let criteria = dataManager.appData.visits
            .filter { $0.cafeId == cafeID && $0.context == .cafe }
            .flatMap { $0.v3Reflection?.contextCriteria ?? [] }
            .filter { $0.isRelevant && $0.score >= 4 }
        return criteria.reduce(into: [String]()) { result, criterion in
            let normalized = criterion.name.lowercased()
            for (needle, tag) in mappings where normalized.contains(needle) {
                if !result.contains(tag) { result.append(tag) }
            }
        }
    }

    private func selectRecommendation(_ recommendation: ForYouRecommendation) {
        selectedRecommendationID = recommendation.id
        selectedCafe = recommendation.cafe
        discoveryScope = .forYou
        if let coordinate = recommendation.cafe.location {
            region = MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )
        }
    }

    @MainActor
    private func refreshWalkingETA() async {
        selectedWalkingMinutes = nil
        guard let recommendation = selectedForYouRecommendation else { return }
        if MugshotLaunchEnvironment.isUITesting {
            guard let distance = recommendation.distanceMeters else { return }
            selectedWalkingMinutes = max(1, Int((distance / 80).rounded()))
            return
        }
        guard let userLocation = locationManager.getCurrentLocation() else { return }
        let destination = CLLocation(
            latitude: recommendation.candidate.latitude,
            longitude: recommendation.candidate.longitude
        )
        // Remote-city planning should never advertise a days-long walk from
        // the person's current city. In that state, the card keeps the
        // region-relative distance and omits walking time.
        guard userLocation.distance(from: destination) <= 50_000 else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(
            placemark: MKPlacemark(coordinate: userLocation.coordinate)
        )
        request.destination = recommendation.candidate.mapItem
        request.transportType = .walking
        do {
            let eta = try await MKDirections(request: request).calculateETA()
            guard recommendation.id == selectedForYouRecommendation?.id else { return }
            selectedWalkingMinutes = max(1, Int((eta.expectedTravelTime / 60).rounded()))
        } catch {
            selectedWalkingMinutes = nil
        }
    }

    private var discoveryRankingLocation: CLLocation? {
        let regionLocation = CLLocation(
            latitude: effectiveRegion.center.latitude,
            longitude: effectiveRegion.center.longitude
        )
        guard !MugshotLaunchEnvironment.isUITesting,
              let currentLocation = locationManager.getCurrentLocation(),
              currentLocation.distance(from: regionLocation) <= 50_000 else {
            return regionLocation
        }
        return currentLocation
    }

    private func openRecommendation(_ recommendation: ForYouRecommendation) {
        selectRecommendation(recommendation)
        showCafeDetail = true
        MugshotAnalytics.shared.capture(.discovery(
            action: .recommendationOpened,
            source: .forYou,
            surface: .forYou,
            rankingVersion: recommendation.rankingVersion,
            cafeID: recommendation.candidate.remoteCafeID
        ))
        recordDiscoveryInteraction(
            recommendation,
            kind: .recommendationOpened
        )
    }

    private func openDirections(for recommendation: ForYouRecommendation) {
        recommendation.candidate.mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
        ])
        MugshotAnalytics.shared.capture(.discovery(
            action: .directionsRequested,
            source: .forYou,
            surface: .forYou,
            rankingVersion: recommendation.rankingVersion,
            cafeID: recommendation.candidate.remoteCafeID
        ))
        recordDiscoveryInteraction(
            recommendation,
            kind: .directionsRequested
        )
    }

    private func toggleWantToTry(for recommendation: ForYouRecommendation) {
        let targetValue = !recommendation.candidate.isWantToTry
        let cafe: Cafe
        if targetValue {
            cafe = dataManager.saveDiscoveryCandidate(
                recommendation.candidate,
                wantToTry: true,
                note: recommendation.candidate.discoveryNote,
                source: .forYou
            )
        } else {
            dataManager.toggleCafeWantToTry(recommendation.candidate.localID)
            cafe = dataManager.getCafe(id: recommendation.candidate.localID)
                ?? recommendation.cafe
        }

        appleCafeDiscovery.refreshLocalState(knownCafes: dataManager.appData.cafes)
        rebuildForYouRecommendations()
        MugshotAnalytics.shared.capture(.discovery(
            action: .cafeSaved,
            source: .forYou,
            surface: .forYou,
            rankingVersion: recommendation.rankingVersion,
            cafeID: cafe.remoteCafeId
        ))

        guard let userID = authModel.authenticatedUser?.id else { return }
        Task {
            do {
                let client = try SupabaseClientProvider.shared.client()
                let summary = try await CafeStateService(client: client).setCafeState(
                    userId: userID,
                    cafe: cafe,
                    isFavorite: cafe.isFavorite,
                    wantToTry: targetValue,
                    discoveryNote: cafe.discoveryNote,
                    discoverySource: targetValue ? .forYou : nil,
                    discoveredAt: targetValue ? cafe.discoveredAt ?? .now : nil
                )
                if targetValue {
                    _ = try? await DiscoveryInteractionService(client: client).record(
                        cafeID: summary.cafe.id,
                        appleMapsPlaceID: summary.cafe.appleMapsPlaceID,
                        source: .forYou,
                        kind: .cafeSaved,
                        rankingVersion: recommendation.rankingVersion
                    )
                }
                await MainActor.run {
                    _ = dataManager.applyRemoteCafeState(summary)
                    appleCafeDiscovery.refreshLocalState(knownCafes: dataManager.appData.cafes)
                    rebuildForYouRecommendations()
                }
            } catch {
                await MainActor.run {
                    remoteStateError = MugshotUserFacingError.message(for: error, context: .social)
                }
            }
        }
    }

    private func recordDiscoveryInteraction(
        _ recommendation: ForYouRecommendation,
        kind: DiscoveryInteractionKind
    ) {
        guard authModel.authenticatedUser?.id != nil else { return }
        Task {
            guard let client = try? SupabaseClientProvider.shared.client() else { return }
            _ = try? await DiscoveryInteractionService(client: client).record(
                cafeID: recommendation.candidate.remoteCafeID,
                appleMapsPlaceID: recommendation.candidate.appleMapsPlaceID,
                source: .forYou,
                kind: kind,
                rankingVersion: recommendation.rankingVersion
            )
        }
    }

    private var localAccountScope: LocalAccountScope {
        .forUserID(
            authModel.authenticatedUser?.id
                ?? dataManager.appData.currentUser?.id
        )
    }

    private var savedSelection: SavedMapSelection? {
        guard let selection = tabCoordinator.savedMapSelection,
              selection.ownerID == localAccountScope.userID else { return nil }
        return selection
    }

    private var showsSavedMap: Bool { savedSelection != nil }

    private var savedMapCafes: [Cafe] {
        savedSelection?.resolve(in: dataManager.personalLibraryCafes, ownerID: localAccountScope.userID) ?? []
    }

    private func clearSavedMap() {
        guard showsSavedMap else { return }
        tabCoordinator.clearSavedMapSelection()
        selectedCafe = nil
        hasPendingAreaSearch = false
    }

    private func presentSavedMap() {
        guard showsSavedMap else { return }
        isSearchFieldFocused = false
        isSearchActive = false
        searchText = ""
        savedOverviewRegion = nil
        activeMapLoadID = nil
        showCafeDetail = false
        selectedCafe = nil
        friendPreviewCafe = nil
        clusterSelection = nil
        forYouListPresentation = nil
        userTrackingMode = .none
        hasPendingAreaSearch = false
        shouldCenterOnNextLocationUpdate = false
        hasInitializedLocation = true
        let permission = locationManager.authorizationStatus
        showLocationMessage = permission == .denied || permission == .restricted
        if let fitted = SavedMapSelection.region(for: savedMapCafes) { region = fitted }
    }

    private var personalMapPins: [RemoteMapPin] {
        guard let userID = authModel.authenticatedUser?.id else {
            return remoteMapPins
        }
        return dataManager.personalMapSnapshot(for: userID)?.pins ?? remoteMapPins
    }

    @MainActor
    private func presentPendingSavedCafeIfNeeded() {
        guard let cafe = tabCoordinator.consumePendingMapCafe() else { return }
        isPresentingPendingSavedCafe = true
        discoveryScope = .all
        isSearchActive = false
        isSearchFieldFocused = false
        searchText = ""
        selectedCafe = cafe
        if let location = cafe.location {
            region = MKCoordinateRegion(
                center: location,
                span: MKCoordinateSpan(latitudeDelta: 0.025, longitudeDelta: 0.025)
            )
        }
        withAnimation(DesignSystem.Motion.base) {
            showCafeDetail = true
        }
        DispatchQueue.main.async {
            isPresentingPendingSavedCafe = false
        }
    }

    private func initializeLocationIfNeeded() {
        #if DEBUG
        if let debugArea {
            if region == nil { region = debugArea }
            hasInitializedLocation = true
            shouldCenterOnNextLocationUpdate = false
            return
        }
        #endif
        if MugshotLaunchEnvironment.isUITesting {
            region = uiTestingRegion
            hasInitializedLocation = true
            return
        }
        // Only initialize once, and only if we have permission
        guard !hasInitializedLocation else { return }
        
        let status = locationManager.authorizationStatus
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            // Check if we already have a location
            if let location = locationManager.getCurrentLocation() {
                hasInitializedLocation = true
                withAnimation {
                    region = MKCoordinateRegion(
                        center: location.coordinate,
                        span: MapInitialCameraPolicy.nearbySpan
                    )
                }
            } else {
                // Start updating to get location
                locationManager.startUpdatingLocation()
            }
        case .denied, .restricted:
            // Use fallback only if truly no location available
            showLocationMessage = true
            if region == nil {
                region = effectiveRegion
            }
        case .notDetermined:
            // Will request permission
            break
        @unknown default:
            break
        }
    }
    
    private var cafesWithLocations: [Cafe] {
        // All overlays public results without persisting them. User pins
        // retain their personal identity, score and saved state.
        let source: [Cafe]
        if authModel.authenticatedUser == nil {
            let localEligibleCafes = dataManager.appData.cafes.filter {
                $0.visitCount > 0 || $0.isFavorite || $0.wantToTry
            }
            switch discoveryScope {
            case .all:
                return MapAreaCafeSearch.merged(localEligibleCafes + discoveryMapCafes + areaSearch.cafes)
            case .forYou:
                source = forYouRecommendations.map(\.cafe)
            case .favorites:
                source = dataManager.appData.cafes.filter(\.isFavorite)
            case .wantToTry:
                source = dataManager.appData.cafes.filter(\.wantToTry)
            case .visited:
                source = dataManager.appData.cafes.filter { $0.visitCount > 0 }
            case .friends:
                source = []
            }
        } else {
            switch discoveryScope {
            case .all:
                return MapAreaCafeSearch.merged(personalMapPins.map(\.localCafe) + discoveryMapCafes + areaSearch.cafes)
            case .forYou:
                source = forYouRecommendations.map(\.cafe)
            case .favorites:
                source = personalMapPins.filter(\.isFavorite).map(\.localCafe)
            case .wantToTry:
                source = personalMapPins.filter(\.wantToTry).map(\.localCafe)
            case .visited:
                source = personalMapPins.filter { $0.visitCount > 0 }.map(\.localCafe)
            case .friends:
                source = discoveryMapCafes
            }
        }

        return source.reduce(into: [Cafe]()) { cafes, cafe in
            guard cafe.location != nil,
                  !cafes.contains(where: { $0.id == cafe.id }) else { return }
            cafes.append(cafe)
        }
    }

    private var personalJournalCafeIDs: Set<UUID> {
        let cafes: [Cafe]
        if authModel.authenticatedUser == nil {
            cafes = dataManager.appData.cafes
        } else {
            cafes = personalMapPins.map(\.localCafe)
        }
        return MapDiscoveryEligibility.personalJournalCafeIDs(in: cafes)
    }

    private var netNewDiscoveryMapCafes: [Cafe] {
        discoveryMapCafes.filter { cafe in
            let remoteID = cafe.remoteCafeId ?? cafe.id
            guard let discoveryCafe = discoveryCafesByID[remoteID] else { return false }
            return MapDiscoveryEligibility.isNetNew(
                discoveryCafe,
                excluding: personalJournalCafeIDs
            )
        }
    }

    private var personalPinScoresByCafeID: [UUID: MapPinScore] {
        guard authModel.authenticatedUser != nil else {
            return localPinScoresByCafeID
        }
        return Dictionary(
            uniqueKeysWithValues: personalMapPins.compactMap { pin in
                pin.score.map { (pin.id, $0) }
            }
        )
    }

    private var localPinScoresByCafeID: [UUID: MapPinScore] {
        let visits = dataManager.appData.visits.filter {
            $0.context == .cafe && $0.overallScore > 0
        }
        return Dictionary(grouping: visits, by: \.cafeId).compactMapValues { cafeVisits in
            MapPinScoreResolver.personalMugshotAverage(
                cafeVisits.map {
                    MapSipScoreSeed(
                        overallScore: $0.overallScore,
                        cafeSessionID: $0.cafeSessionID,
                        mugshotScore: $0.v3Reflection?.mugshotScore
                    )
                }
            )
        }
    }

    private var friendPinScoresByCafeID: [UUID: MapPinScore] {
        discoveryCafesByID.reduce(into: [:]) { result, entry in
            let cafeID = entry.key
            if let summary = friendCafeSummariesByID[cafeID],
               let cafeScore = MapPinScoreResolver.resolve(
                   sips: [],
                   cafeSummary: summary,
                   audience: .friends,
                   contributorCount: summary.contributorCount
               ) {
                result[cafeID] = cafeScore
            } else if let sipScore = friendSipSummariesByID[cafeID]?.mapPinScore {
                result[cafeID] = sipScore
            }
        }
    }

    /// All, Favorites, Want to Try, and Visited are personal map views.
    /// Friend and discovery eligibility can add neutral pins to All, but never
    /// lends those pins somebody else's score.
    private var pinScoresByCafeID: [UUID: MapPinScore] {
        if showsSavedMap {
            let scores = personalPinScoresByCafeID
            return savedMapCafes.reduce(into: [:]) { pins, cafe in
                pins[cafe.id] = scores[cafe.remoteCafeId ?? cafe.id] ?? scores[cafe.id]
            }
        }
        return switch discoveryScope {
        case .forYou: [:]
        case .friends: friendPinScoresByCafeID
        default: personalPinScoresByCafeID
        }
    }

    private var displayedPinScoresByCafeID: [UUID: MapPinScore] {
        let displayedIDs = Set(displayedMapCafes.map(\.id))
        return pinScoresByCafeID.filter { displayedIDs.contains($0.key) }
    }

    private var friendCountsByCafeID: [UUID: Int] {
        if showsSavedMap { return [:] }
        guard discoveryScope == .friends || discoveryScope == .all else { return [:] }
        return discoveryCafesByID.mapValues(\.friendCount)
    }

    private var mapPlaceNamesByCafeID: [UUID: String] {
        var placeNames = personalMapPins.reduce(into: [UUID: String]()) { result, pin in
            if let city = pin.cafe.city?.trimmingCharacters(in: .whitespacesAndNewlines),
               !city.isEmpty {
                result[pin.id] = city
            }
        }
        for (id, discoveryCafe) in discoveryCafesByID {
            if let city = discoveryCafe.city?.trimmingCharacters(in: .whitespacesAndNewlines),
               !city.isEmpty {
                placeNames[id] = city
            }
        }
        return AdaptiveMapPlaceNameResolver.names(
            for: displayedMapCafes,
            authoritativeNames: placeNames
        )
    }

    private var effectiveDiscoveryRadiusKM: Double {
        MapDiscoveryRadius.kilometers(forMiles: discoveryRadiusMiles)
    }

    private var displayedMapCafes: [Cafe] {
        if showsSavedMap { return savedMapCafes }
        let query = searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        guard !query.isEmpty else { return cafesWithLocations }

        let knownMatches = cafesWithLocations.filter { cafe in
            [cafe.name, cafe.address, cafe.consumerPlaceCategory ?? ""]
                .joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .contains(query)
        }

        return (knownMatches + searchPreviewCafes).reduce(into: [Cafe]()) { result, cafe in
            let isDuplicate = result.contains { existing in
                guard let lhs = existing.location, let rhs = cafe.location else {
                    return existing.id == cafe.id
                }
                return abs(lhs.latitude - rhs.latitude) < 0.0001 &&
                    abs(lhs.longitude - rhs.longitude) < 0.0001
            }
            if !isDuplicate { result.append(cafe) }
        }
    }

    private static func searchPreviewCafe(from mapItem: MKMapItem) -> Cafe? {
        guard let location = mapItem.placemark.location?.coordinate else { return nil }
        return Cafe(
            name: mapItem.name ?? "Place",
            location: location,
            address: MapSearchService.subtitle(for: mapItem),
            appleMapsPlaceID: mapItem.identifier?.rawValue,
            websiteURL: mapItem.url?.absoluteString,
            placeCategory: mapItem.pointOfInterestCategory?.rawValue
        )
    }

    @MainActor
    private func loadRemoteMapPins() async {
        guard !showsSavedMap, tabIsActive else { return }
        #if DEBUG
        guard debugArea == nil else { return }
        // The local library journey owns its fixture. Never mix remote pins
        // with its saved places. Offline and retry scenarios use the real loader.
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-local-map-library") {
            rebuildForYouRecommendations()
            return
        }
        #endif
        let signature = "\(authModel.authenticatedUser?.id.uuidString ?? "guest")|\(dataManager.journalRevision)|\(discoveryScope.rawValue)|\(discoveryRadiusMiles)"
        if signature == lastMapSignature, let lastMapLoad, Date().timeIntervalSince(lastMapLoad) < 60 { return }
        let loadID = UUID()
        activeMapLoadID = loadID
        guard let userId = authModel.authenticatedUser?.id else {
            do {
                let client = try SupabaseClientProvider.shared.client()
                let service = SocialDiscoveryService(client: client)
                let discovery = try await fetchDiscoveryCafes(
                    service: service,
                    isAuthenticated: false
                )
                guard activeMapLoadID == loadID, !Task.isCancelled else { return }
                remoteMapPins = []
                discoveryMapCafes = discovery.map(\.localCafe)
                discoveryCafesByID = Dictionary(uniqueKeysWithValues: discovery.map { ($0.id, $0) })
                friendCafeSummariesByID = [:]
                friendSipSummariesByID = [:]
                lastMapLoad = Date(); lastMapSignature = signature
                remoteStateError = nil
                remoteMapPinUserId = nil
                rebuildForYouRecommendations()
            } catch {
                guard activeMapLoadID == loadID, !Task.isCancelled else { return }
                remoteStateError = MugshotUserFacingError.message(for: error, context: .loading)
            }
            return
        }

        if remoteMapPinUserId != userId {
            remoteMapPins = dataManager.personalMapSnapshot(for: userId)?.pins ?? []
            remoteMapPinUserId = userId
        }

        do {
            let client = try SupabaseClientProvider.shared.client()
            let snapshot = try await PerformanceMonitor.measure("Map initial data") {
                try await MapPinService(
                    visitService: VisitService(client: client),
                    cafeStateService: CafeStateService(client: client),
                    cafeSessionService: CafeSessionService(client: client)
                ).fetchSnapshot(userId: userId)
            }

            let discovery = try await fetchDiscoveryCafes(
                service: SocialDiscoveryService(client: client),
                isAuthenticated: true
            )

            let friendCafeIDs = discoveryScope == .friends
                ? discovery.map(\.id)
                : []
            let cafeSessionService = CafeSessionService(client: client)
            async let cafeSummariesRequest: [RemoteCafeExperienceSummary] = cafeSessionService
                .fetchCafeSummaries(cafeIDs: friendCafeIDs, scope: .friends)
            async let sipSummariesRequest: [RemoteFriendMapSipSummary]? = try? cafeSessionService
                .fetchFriendMapSipSummaries(cafeIDs: friendCafeIDs)
            let (friendCafeSummaries, friendSipSummaries) = try await (
                cafeSummariesRequest,
                sipSummariesRequest
            )

            guard activeMapLoadID == loadID, !Task.isCancelled else { return }
            remoteMapPins = snapshot.pins
            discoveryMapCafes = discovery.map(\.localCafe)
            discoveryCafesByID = Dictionary(uniqueKeysWithValues: discovery.map { ($0.id, $0) })
            friendCafeSummariesByID = Dictionary(
                uniqueKeysWithValues: friendCafeSummaries.map { ($0.cafeID, $0) }
            )
            friendSipSummariesByID = Dictionary(
                uniqueKeysWithValues: (friendSipSummaries ?? []).map { ($0.cafeID, $0) }
            )
            lastMapLoad = Date(); lastMapSignature = signature
            dataManager.applyPersonalMapSnapshot(snapshot, for: userId)
            remoteMapPinUserId = userId
            if let selectedID = selectedCafe.map({ $0.remoteCafeId ?? $0.id }),
               let refreshedSelection = snapshot.pins
                .map(\.localCafe)
                .first(where: { ($0.remoteCafeId ?? $0.id) == selectedID }) {
                selectedCafe = refreshedSelection
            }
            remoteStateError = nil
            rebuildForYouRecommendations()
        } catch {
            guard activeMapLoadID == loadID, !Task.isCancelled else { return }
            remoteStateError = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }

    private func fetchDiscoveryCafes(
        service: SocialDiscoveryService,
        isAuthenticated: Bool
    ) async throws -> [DiscoveryCafe] {
        var result: [DiscoveryCafe] = []
        for section in discoveryScope.sections(isAuthenticated: isAuthenticated) {
            let rows: [DiscoveryCafe]
            if isAuthenticated {
                if section == .lovedByFriends {
                    rows = try await service.friendCafeDiscovery(
                        location: locationManager.location,
                        radiusKM: effectiveDiscoveryRadiusKM,
                        limit: 50
                    )
                } else {
                    rows = try await service.discovery(
                        section: section,
                        location: locationManager.location,
                        radiusKM: effectiveDiscoveryRadiusKM,
                        limit: 50
                    )
                }
            } else {
                rows = try await service.publicDiscovery(
                    section: section,
                    location: locationManager.location,
                    radiusKM: effectiveDiscoveryRadiusKM,
                    limit: 50
                )
            }
            result.append(contentsOf: rows)
        }

        return result.reduce(into: [DiscoveryCafe]()) { cafes, cafe in
            if !cafes.contains(where: { $0.id == cafe.id }) {
                cafes.append(cafe)
            }
        }
    }

    private func handleMapCafeTap(_ cafe: Cafe) {
        selectedCafe = cafe
        if showsSavedMap {
            friendPreviewCafe = nil
            showCafeDetail = true
        } else if discoveryScope == .forYou {
            selectedRecommendationID = forYouRecommendations.first(where: { $0.cafe.id == cafe.id })?.id
            friendPreviewCafe = nil
            showCafeDetail = false
        } else if discoveryScope == .friends {
            friendPreviewCafe = cafe
            showCafeDetail = false
        } else {
            friendPreviewCafe = nil
            showCafeDetail = true
        }
        isSearchActive = false
    }
}

private struct ForYouListPresentation: Identifiable {
    let id = UUID()
}

private struct MapClusterSelection: Identifiable {
    let id = UUID()
    let cafes: [Cafe]
}

private struct MapClusterCafeListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let cafes: [Cafe]
    let pinScores: [UUID: MapPinScore]
    let onSelect: (Cafe) -> Void

    private var sortedCafes: [Cafe] {
        cafes.sorted { lhs, rhs in
            let lhsScore = pinScores[lhs.id]?.value ?? -1
            let rhsScore = pinScores[rhs.id]?.value ?? -1
            if lhsScore == rhsScore {
                return lhs.consumerDisplayName.localizedCaseInsensitiveCompare(
                    rhs.consumerDisplayName
                ) == .orderedAscending
            }
            return lhsScore > rhsScore
        }
    }

    var body: some View {
        NavigationStack {
            List(sortedCafes) { cafe in
                Button {
                    dismiss()
                    onSelect(cafe)
                } label: {
                    let layout = textSize >= .xLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cafe.consumerDisplayName)
                                .font(.headline)
                                .foregroundColor(.espressoBrown)
                            if !cafe.address.isEmpty {
                                Text(cafe.address)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.roastBrown)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if let score = pinScores[cafe.id] {
                            mapScoreLabel(score, textSize: textSize)
                        } else {
                            Image(systemName: "cup.and.saucer.fill")
                                .foregroundColor(.mugshotSage)
                                .accessibilityLabel("Not rated")
                        }
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: 48)
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel([
                    cafe.consumerDisplayName, cafe.address.remoteTrimmedNonEmpty,
                    pinScores[cafe.id]?.accessibilityLabel ?? "Not rated"
                ].compactMap { $0 }.joined(separator: ", "))
                .accessibilityHint("Shows cafe details")
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .navigationTitle("\(cafes.count) \(cafes.count == 1 ? "cafe" : "cafes")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Map Pin Presentation

enum MapPinRatingBand: String, Equatable {
    case high
    case middle
    case low
    case unrated

    init(score: Double?) {
        guard let score, score > 0, score.isFinite else {
            self = .unrated
            return
        }
        if score >= 4 {
            self = .high
        } else if score >= 3 {
            self = .middle
        } else {
            self = .low
        }
    }

    var color: Color {
        switch self {
        case .high: .mapPinHigh
        case .middle: .mapPinMiddle
        case .low: .mapPinLow
        case .unrated: .mugshotMint
        }
    }

    var usesDarkForeground: Bool {
        self == .middle || self == .unrated
    }
}

enum MapPinPrimaryKind: String, Equatable {
    case forYou
    case journal
    case friends
    case favorite
    case wantToTry
}

struct MapPinPresentation: Equatable {
    let primaryKind: MapPinPrimaryKind
    let score: Double?
    let friendCount: Int
    let showsFavoriteBadge: Bool
    let showsWantToTryBadge: Bool
    let showsFriendsBadge: Bool

    var ratingBand: MapPinRatingBand {
        MapPinRatingBand(score: score)
    }

    var scoreText: String? {
        score.map { String(format: "%.1f", $0) }
    }

    var hasStateBadges: Bool {
        showsFavoriteBadge || showsWantToTryBadge || showsFriendsBadge
    }

    static func resolve(
        scope: MapDiscoveryScope,
        cafe: Cafe,
        pinScore: MapPinScore?,
        friendCount: Int
    ) -> MapPinPresentation {
        let primaryKind: MapPinPrimaryKind
        switch scope {
        case .forYou:
            primaryKind = .forYou
        case .friends:
            primaryKind = .friends
        case .favorites:
            primaryKind = .favorite
        case .wantToTry:
            primaryKind = .wantToTry
        case .visited, .all:
            primaryKind = .journal
        }

        return MapPinPresentation(
            primaryKind: primaryKind,
            score: pinScore?.value,
            friendCount: max(friendCount, 0),
            showsFavoriteBadge: scope == .all && cafe.isFavorite,
            showsWantToTryBadge: scope == .all && cafe.wantToTry,
            showsFriendsBadge: scope == .all && friendCount > 0
        )
    }
}

final class MugshotTravelPinAnnotationView: MKAnnotationView {
    private let stemLayer = CAShapeLayer()
    private let headView = UIView()
    private let ratingLabel = UILabel()
    private let glyphView = UIImageView()
    private var lastPresentation: MapPinPresentation?
    private var lastStyle: ZoomAdaptiveMapPinStyle?

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(
            origin: .zero,
            size: CGSize(
                width: ZoomAdaptiveMapPinStyle.hitTargetSize,
                height: ZoomAdaptiveMapPinStyle.hitTargetSize
            )
        )
        centerOffset = CGPoint(
            x: 0,
            y: -ZoomAdaptiveMapPinStyle.hitTargetSize / 2
        )
        backgroundColor = .clear

        stemLayer.lineCap = .round
        layer.addSublayer(stemLayer)

        headView.isUserInteractionEnabled = false
        headView.layer.shadowColor = UIColor.black.cgColor
        headView.layer.shadowOpacity = 0.18
        headView.layer.shadowRadius = 2.5
        headView.layer.shadowOffset = CGSize(width: 0, height: 1.5)
        addSubview(headView)

        ratingLabel.textAlignment = .center
        ratingLabel.adjustsFontSizeToFitWidth = true
        ratingLabel.minimumScaleFactor = 0.75
        headView.addSubview(ratingLabel)

        glyphView.contentMode = .scaleAspectFit
        headView.addSubview(glyphView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        lastPresentation = nil
        lastStyle = nil
    }

    func configure(
        presentation: MapPinPresentation,
        style: ZoomAdaptiveMapPinStyle
    ) {
        guard presentation != lastPresentation || style != lastStyle else { return }
        lastPresentation = presentation
        lastStyle = style

        let headDiameter = style.headDiameter
        let stemLength = style.stemLength
        let headOriginY = bounds.height - headDiameter - stemLength
        let headFrame = CGRect(
            x: (bounds.width - headDiameter) / 2,
            y: headOriginY,
            width: headDiameter,
            height: headDiameter
        )
        let color = UIColor(presentation.ratingBand.color)
        let foreground = presentation.ratingBand.usesDarkForeground
            ? UIColor(Color.espressoBrown)
            : UIColor(Color.foamWhite)

        stemLayer.frame = bounds
        stemLayer.path = UIBezierPath(
            roundedRect: CGRect(
                x: (bounds.width - max(1, headDiameter * 0.09)) / 2,
                y: headFrame.maxY - max(1, headDiameter * 0.08),
                width: max(1, headDiameter * 0.09),
                height: stemLength + max(1, headDiameter * 0.08)
            ),
            cornerRadius: max(0.5, headDiameter * 0.045)
        ).cgPath
        stemLayer.fillColor = color.darker(by: 0.24).cgColor

        headView.frame = headFrame
        headView.backgroundColor = color
        headView.layer.cornerRadius = headDiameter / 2
        headView.layer.borderWidth = max(0.65, headDiameter * 0.055)
        headView.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor

        let canShowDetail = headDiameter >= 22
        let displaysRating = canShowDetail && style.showsRating && presentation.scoreText != nil
        ratingLabel.isHidden = !displaysRating
        ratingLabel.frame = headView.bounds.insetBy(dx: headDiameter * 0.12, dy: 0)
        ratingLabel.text = presentation.scoreText
        ratingLabel.textColor = foreground
        ratingLabel.font = .systemFont(
            ofSize: max(9, headDiameter * 0.37),
            weight: .bold
        )

        glyphView.isHidden = displaysRating || !canShowDetail
        glyphView.image = UIImage(systemName: glyphName(for: presentation.primaryKind))
        glyphView.tintColor = foreground
        glyphView.frame = headView.bounds.insetBy(
            dx: headDiameter * 0.28,
            dy: headDiameter * 0.28
        )

        accessibilityValue = displaysRating
            ? "Rating visible at this zoom"
            : "Rating hidden at this zoom"
    }

    private func glyphName(for kind: MapPinPrimaryKind) -> String {
        switch kind {
        case .forYou: "sparkles"
        case .journal: "cup.and.saucer.fill"
        case .friends: "person.2.fill"
        case .favorite: "heart.fill"
        case .wantToTry: "bookmark.fill"
        }
    }
}

private extension UIColor {
    func darker(by amount: CGFloat) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return self
        }
        return UIColor(
            red: max(0, red * (1 - amount)),
            green: max(0, green * (1 - amount)),
            blue: max(0, blue * (1 - amount)),
            alpha: alpha
        )
    }
}

// MARK: - Map View Representable (to hide POIs)

enum MapPresentationMode: Equatable {
    case discovery
    case profilePins
}

struct MapViewRepresentable: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    let cafes: [Cafe]
    let highlightedCafe: Cafe?
    let friendCounts: [UUID: Int]
    let pinScores: [UUID: MapPinScore]
    let placeNames: [UUID: String]
    let showsFriendContext: Bool
    var scope: MapDiscoveryScope = .all
    var presentationMode: MapPresentationMode = .discovery
    let showsUserLocation: Bool
    @Binding var trackingMode: MKUserTrackingMode
    let onCafeTap: (Cafe) -> Void
    let onClusterListRequested: ([Cafe]) -> Void
    var onUserRegionChange: (MKCoordinateRegion) -> Void = { _ in }

    private var displayedCafes: [Cafe] {
        AdaptiveMapAnnotationSnapshot(
            cafes: cafes,
            highlightedCafe: highlightedCafe
        ).cafes
    }
    
    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()

        // Seed the initial camera before attaching the delegate. Otherwise
        // MapKit reports the broad fallback as an in-flight camera change and
        // can overwrite the first current-location region that SwiftUI sends.
        mapView.region = region
        mapView.delegate = context.coordinator
        mapView.accessibilityIdentifier = "map.surface"

        if MugshotLaunchEnvironment.isUITesting {
            let gestureGuide = UIView()
            gestureGuide.translatesAutoresizingMaskIntoConstraints = false
            gestureGuide.backgroundColor = .clear
            gestureGuide.isUserInteractionEnabled = false
            gestureGuide.isAccessibilityElement = true
            gestureGuide.accessibilityIdentifier = "map.gestureSurface"
            gestureGuide.accessibilityLabel = "Map gesture surface"
            mapView.addSubview(gestureGuide)
            NSLayoutConstraint.activate([
                gestureGuide.centerXAnchor.constraint(equalTo: mapView.centerXAnchor),
                gestureGuide.centerYAnchor.constraint(equalTo: mapView.centerYAnchor, constant: -20),
                gestureGuide.widthAnchor.constraint(equalToConstant: 240),
                gestureGuide.heightAnchor.constraint(equalToConstant: 280)
            ])
        }
        
        // Keep the standard MapKit blue puck so the map has the same
        // orientation anchor people expect from Apple Maps.
        mapView.showsUserLocation = showsUserLocation
        mapView.userTrackingMode = trackingMode
        
        // Hide points of interest
        mapView.pointOfInterestFilter = .excludingAll
        
        // Keep roads and basic geography
        mapView.showsBuildings = false
        mapView.showsTraffic = false
        
        return mapView
    }
    
    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self

        if mapView.showsUserLocation != showsUserLocation {
            mapView.showsUserLocation = showsUserLocation
        }

        if mapView.userTrackingMode != trackingMode {
            mapView.setUserTrackingMode(trackingMode, animated: true)
        }

        // Update region if needed. If MapKit is still settling an older camera
        // change, retain the newest SwiftUI request and apply it immediately
        // afterward instead of allowing the stale delegate callback to win.
        let needsRegionUpdate =
            abs(mapView.region.center.latitude - region.center.latitude) > 0.001 ||
            abs(mapView.region.center.longitude - region.center.longitude) > 0.001 ||
            abs(mapView.region.span.latitudeDelta - region.span.latitudeDelta) > 0.001 ||
            abs(mapView.region.span.longitudeDelta - region.span.longitudeDelta) > 0.001
        if needsRegionUpdate {
            if context.coordinator.isCameraChanging {
                if MapCameraReconciliationPolicy.shouldQueueExternalRegion(
                    cameraIsChanging: true,
                    cameraSourceRegion: context.coordinator.cameraSourceRegion,
                    requestedRegion: region
                ) {
                    context.coordinator.queuedExternalRegion = region
                }
            } else {
                mapView.setRegion(region, animated: true)
            }
        }

        let dataChanged = context.coordinator.lastDisplayedCafes != displayedCafes
            || context.coordinator.lastPlaceNames != placeNames
            || context.coordinator.lastHighlightedCafeID != highlightedCafe?.id
        let presentationChanged = context.coordinator.lastFriendCounts != friendCounts
            || context.coordinator.lastPinScores != pinScores
            || context.coordinator.lastShowsFriendContext != showsFriendContext
            || context.coordinator.lastScope != scope
            || context.coordinator.lastPresentationMode != presentationMode

        context.coordinator.lastDisplayedCafes = displayedCafes
        context.coordinator.lastPlaceNames = placeNames
        context.coordinator.lastHighlightedCafeID = highlightedCafe?.id
        context.coordinator.lastFriendCounts = friendCounts
        context.coordinator.lastPinScores = pinScores
        context.coordinator.lastShowsFriendContext = showsFriendContext
        context.coordinator.lastScope = scope
        context.coordinator.lastPresentationMode = presentationMode
        context.coordinator.reconcileAnnotations(
            in: mapView,
            forceRefresh: dataChanged || presentationChanged
        )
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MapViewRepresentable
        var lastFriendCounts: [UUID: Int]
        var lastPinScores: [UUID: MapPinScore]
        var lastShowsFriendContext: Bool
        var lastScope: MapDiscoveryScope
        var lastPresentationMode: MapPresentationMode
        var lastDisplayedCafes: [Cafe]
        var lastPlaceNames: [UUID: String]
        var lastHighlightedCafeID: UUID?
        var displayMode: AdaptiveMapDisplayMode = .cafes
        var cafeClusteringEnabled = false
        var currentPinStyle: ZoomAdaptiveMapPinStyle?
        var ratingsAreVisible = false
        var isCameraChanging = false
        var queuedExternalRegion: MKCoordinateRegion?
        var cameraSourceRegion: MKCoordinateRegion?
        private var cameraChangeWasUserInitiated = false
        private var cameraSettledWorkItem: DispatchWorkItem?

        init(parent: MapViewRepresentable) {
            self.parent = parent
            lastFriendCounts = parent.friendCounts
            lastPinScores = parent.pinScores
            lastShowsFriendContext = parent.showsFriendContext
            lastScope = parent.scope
            lastPresentationMode = parent.presentationMode
            lastDisplayedCafes = parent.displayedCafes
            lastPlaceNames = parent.placeNames
            lastHighlightedCafeID = parent.highlightedCafe?.id
        }

        func reconcileAnnotations(in mapView: MKMapView, forceRefresh: Bool = false) {
            if parent.presentationMode == .profilePins {
                guard forceRefresh || applicationAnnotations(in: mapView).isEmpty else { return }
                mapView.removeAnnotations(applicationAnnotations(in: mapView))
                displayMode = .cafes
                cafeClusteringEnabled = false
                mapView.addAnnotations(parent.displayedCafes.map(CafeAnnotation.init))
                return
            }

            let currentAnnotations = applicationAnnotations(in: mapView)
            guard forceRefresh || currentAnnotations.isEmpty else {
                updatePinStyles(in: mapView, force: true)
                return
            }

            mapView.removeAnnotations(currentAnnotations)
            displayMode = .cafes
            cafeClusteringEnabled = false
            mapView.addAnnotations(parent.displayedCafes.map(CafeAnnotation.init))
            updatePinStyles(in: mapView, force: true)
        }

        private func applicationAnnotations(in mapView: MKMapView) -> [MKAnnotation] {
            mapView.annotations.filter {
                $0 is CafeAnnotation || $0 is PlaceAggregateAnnotation
            }
        }

        private func addPlaceAnnotations(to mapView: MKMapView) {
            let highlightedID = parent.highlightedCafe?.id
            let aggregateCafes = parent.displayedCafes.filter { $0.id != highlightedID }
            let aggregates = AdaptiveMapPlaceAggregateBuilder.make(
                cafes: aggregateCafes,
                placeNames: parent.placeNames,
                scores: parent.pinScores,
                friendCounts: parent.friendCounts
            )
            mapView.addAnnotations(aggregates.map(PlaceAggregateAnnotation.init))

            // A selected cafe remains individually identifiable while the
            // surrounding map uses semantic place aggregates.
            if let highlightedCafe = parent.highlightedCafe,
               highlightedCafe.location != nil {
                mapView.addAnnotation(CafeAnnotation(cafe: highlightedCafe))
            }
        }
        
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation, parent.showsUserLocation {
                let identifier = "MugshotUserLocation"
                let userLocationView = mapView.dequeueReusableAnnotationView(
                    withIdentifier: identifier
                ) as? MKUserLocationView ?? MKUserLocationView(
                    annotation: annotation,
                    reuseIdentifier: identifier
                )
                userLocationView.annotation = annotation
                userLocationView.tintColor = .systemBlue
                return userLocationView
            }

            if let cluster = annotation as? MKClusterAnnotation {
                return clusterView(for: cluster, in: mapView)
            }

            if let placeAnnotation = annotation as? PlaceAggregateAnnotation {
                return placeView(for: placeAnnotation, in: mapView)
            }

            guard let cafeAnnotation = annotation as? CafeAnnotation else { return nil }
            
            let cafe = cafeAnnotation.cafe
            if parent.presentationMode == .profilePins {
                let identifier = "MugshotProfileMapPin"
                let annotationView = mapView.dequeueReusableAnnotationView(
                    withIdentifier: identifier
                ) as? MKMarkerAnnotationView ?? MKMarkerAnnotationView(
                    annotation: annotation,
                    reuseIdentifier: identifier
                )
                annotationView.annotation = annotation
                annotationView.canShowCallout = false
                annotationView.markerTintColor = UIColor(Color.mugshotMint)
                annotationView.glyphImage = UIImage(systemName: "cup.and.saucer.fill")
                annotationView.glyphTintColor = UIColor(Color.espressoBrown)
                annotationView.displayPriority = .required
                annotationView.clusteringIdentifier = nil
                annotationView.collisionMode = .circle
                annotationView.isAccessibilityElement = true
                annotationView.accessibilityTraits = .button
                annotationView.accessibilityIdentifier = "profile.map.pin.\(cafe.id.uuidString)"
                annotationView.accessibilityLabel = cafe.name
                annotationView.accessibilityHint = "Shows cafe details"
                return annotationView
            }

            let pinScore = parent.pinScores[cafe.id]
            let presentation = MapPinPresentation.resolve(
                scope: parent.scope,
                cafe: cafe,
                pinScore: pinScore,
                friendCount: parent.friendCounts[cafe.id] ?? 0
            )
            let identifier = "MugshotTravelPin"
            let annotationView = mapView.dequeueReusableAnnotationView(
                withIdentifier: identifier
            ) as? MugshotTravelPinAnnotationView ?? MugshotTravelPinAnnotationView(
                annotation: annotation,
                reuseIdentifier: identifier
            )
            annotationView.annotation = annotation
            annotationView.canShowCallout = false
            annotationView.isEnabled = true
            annotationView.isUserInteractionEnabled = true
            annotationView.clusteringIdentifier = nil
            annotationView.collisionMode = .circle
            annotationView.displayPriority = .required
            annotationView.isAccessibilityElement = true
            annotationView.accessibilityTraits = .button
            annotationView.accessibilityIdentifier = "map.pin.\(cafe.id.uuidString)"
            if parent.showsFriendContext {
                let friendCount = presentation.friendCount
                let scoreDescription = pinScore?.accessibilityLabel ?? "Cafe not rated by friends"
                annotationView.accessibilityLabel = "\(cafe.name), \(scoreDescription), \(friendCount) \(friendCount == 1 ? "friend" : "friends")"
                annotationView.accessibilityHint = "Shows the friends who visited"
            } else {
                let scoreDescription = pinScore.map { ", \($0.accessibilityLabel)" } ?? ", Not rated"
                var stateDescriptions: [String] = []
                if cafe.isFavorite { stateDescriptions.append("Favorite") }
                if cafe.wantToTry { stateDescriptions.append("Want to Try") }
                if presentation.showsFriendsBadge {
                    stateDescriptions.append(
                        "\(presentation.friendCount) \(presentation.friendCount == 1 ? "friend visited" : "friends visited")"
                    )
                }
                let stateDescription = stateDescriptions.isEmpty
                    ? ""
                    : ", " + stateDescriptions.joined(separator: ", ")
                annotationView.accessibilityLabel = cafe.name + scoreDescription + stateDescription
                annotationView.accessibilityHint = "Shows cafe details"
            }
            annotationView.configure(
                presentation: presentation,
                style: resolvedPinStyle(in: mapView)
            )
            return annotationView
        }

        private func resolvedPinStyle(in mapView: MKMapView) -> ZoomAdaptiveMapPinStyle {
            let footprint = AdaptiveMapCameraPolicy.groundFootprintMeters(in: mapView)
            ratingsAreVisible = ZoomAdaptiveMapRatingVisibilityPolicy.isVisible(
                current: ratingsAreVisible,
                groundFootprintMeters: footprint
            )
            return ZoomAdaptiveMapPinStyle.resolve(
                groundFootprintMeters: footprint,
                showsRating: ratingsAreVisible
            )
        }

        private func updatePinStyles(in mapView: MKMapView, force: Bool = false) {
            guard parent.presentationMode == .discovery else { return }
            let style = resolvedPinStyle(in: mapView)
            if !force,
               let currentPinStyle,
               abs(currentPinStyle.headDiameter - style.headDiameter) < 0.15,
               currentPinStyle.showsRating == style.showsRating {
                return
            }
            currentPinStyle = style
            for annotation in mapView.annotations {
                guard let cafeAnnotation = annotation as? CafeAnnotation,
                      let annotationView = mapView.view(for: cafeAnnotation)
                        as? MugshotTravelPinAnnotationView else { continue }
                let cafe = cafeAnnotation.cafe
                annotationView.configure(
                    presentation: MapPinPresentation.resolve(
                        scope: parent.scope,
                        cafe: cafe,
                        pinScore: parent.pinScores[cafe.id],
                        friendCount: parent.friendCounts[cafe.id] ?? 0
                    ),
                    style: style
                )
            }
        }

        private func clusterView(
            for cluster: MKClusterAnnotation,
            in mapView: MKMapView
        ) -> MKAnnotationView {
            let identifier = "MugshotCluster"
            let annotationView = mapView.dequeueReusableAnnotationView(
                withIdentifier: identifier
            ) as? MugshotAggregateAnnotationView ?? MugshotAggregateAnnotationView(
                annotation: cluster,
                reuseIdentifier: identifier
            )
            let members = aggregateContents(in: cluster)
            let placeMembers = cluster.memberAnnotations.compactMap {
                $0 as? PlaceAggregateAnnotation
            }
            let isPlaceCluster = !placeMembers.isEmpty
            let placeLabels = Array(Set(placeMembers.map { $0.aggregate.label })).sorted()
            annotationView.annotation = cluster
            annotationView.configure(
                title: "\(members.summary.cafeCount) \(members.summary.cafeCount == 1 ? "cafe" : "cafes")",
                subtitle: isPlaceCluster
                    ? "\(placeLabels.count) \(placeLabels.count == 1 ? "area" : "areas")"
                    : members.summary.displayedBestScore.map {
                        "Best \(String(format: "%.1f", $0))"
                    } ?? "Explore area",
                summary: members.summary,
                style: .cluster,
                accessibilityLabel: clusterAccessibilityLabel(
                    summary: members.summary,
                    placeLabel: isPlaceCluster
                        ? "Across " + placeLabels.joined(separator: ", ")
                        : nil,
                    includesScore: !isPlaceCluster
                ),
                onShowList: { [weak self] in
                    self?.parent.onClusterListRequested(members.cafes)
                }
            )
            annotationView.clusteringIdentifier = nil
            annotationView.collisionMode = .circle
            annotationView.displayPriority = .required
            return annotationView
        }

        private func placeView(
            for placeAnnotation: PlaceAggregateAnnotation,
            in mapView: MKMapView
        ) -> MKAnnotationView {
            let identifier = "MugshotPlace"
            let annotationView = mapView.dequeueReusableAnnotationView(
                withIdentifier: identifier
            ) as? MugshotAggregateAnnotationView ?? MugshotAggregateAnnotationView(
                annotation: placeAnnotation,
                reuseIdentifier: identifier
            )
            let aggregate = placeAnnotation.aggregate
            annotationView.annotation = placeAnnotation
            annotationView.configure(
                title: aggregate.label,
                subtitle: "\(aggregate.summary.cafeCount) \(aggregate.summary.cafeCount == 1 ? "cafe" : "cafes")",
                summary: aggregate.summary,
                style: .place,
                accessibilityLabel: clusterAccessibilityLabel(
                    summary: aggregate.summary,
                    placeLabel: aggregate.label,
                    includesScore: false
                ),
                onShowList: { [weak self] in
                    self?.parent.onClusterListRequested(aggregate.cafes)
                }
            )
            annotationView.clusteringIdentifier = "MugshotPlace"
            annotationView.collisionMode = .rectangle
            annotationView.displayPriority = .required
            return annotationView
        }

        private func clusterAccessibilityLabel(
            summary: AdaptiveMapClusterSummary,
            placeLabel: String?,
            includesScore: Bool
        ) -> String {
            var components: [String] = []
            if let placeLabel {
                components.append(placeLabel)
            }
            components.append(
                "\(summary.cafeCount) \(summary.cafeCount == 1 ? "cafe" : "cafes")"
            )
            if includesScore, let bestScore = summary.displayedBestScore {
                components.append("best score \(String(format: "%.1f", bestScore))")
            }
            if summary.ratedCount > 0 {
                components.append("\(summary.ratedCount) rated")
            }
            if summary.favoriteCount > 0 {
                components.append(
                    "\(summary.favoriteCount) \(summary.favoriteCount == 1 ? "favorite" : "favorites")"
                )
            }
            if summary.wantToTryCount > 0 {
                components.append("\(summary.wantToTryCount) want to try")
            }
            if summary.friendCafeCount > 0 {
                components.append(
                    "friend activity at \(summary.friendCafeCount) \(summary.friendCafeCount == 1 ? "cafe" : "cafes")"
                )
            }
            return components.joined(separator: ", ")
        }

        private func createPinContainer(_ presentation: MapPinPresentation) -> UIView {
            if presentation.primaryKind == .friends {
                return createFriendPin(size: 48, presentation: presentation)
            }

            let primarySize: CGFloat = 38
            let canvasSize: CGFloat = presentation.hasStateBadges ? 52 : primarySize
            let primaryOrigin = (canvasSize - primarySize) / 2
            let container = UIView(
                frame: CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
            )
            container.backgroundColor = .clear

            let primaryView: UIView
            switch presentation.primaryKind {
            case .forYou:
                primaryView = createForYouPin(size: primarySize)
            case .journal:
                primaryView = createDefaultPin(size: primarySize, presentation: presentation)
            case .favorite:
                primaryView = createHeartPin(size: primarySize, presentation: presentation)
            case .wantToTry:
                primaryView = createBookmarkPin(size: primarySize, presentation: presentation)
            case .friends:
                preconditionFailure("Friend pins use their dedicated layout")
            }
            primaryView.frame.origin = CGPoint(x: primaryOrigin, y: primaryOrigin)
            container.addSubview(primaryView)

            if presentation.showsFavoriteBadge {
                container.addSubview(
                    createStateBadge(
                        systemName: "heart.fill",
                        frame: CGRect(x: 0, y: 0, width: 18, height: 18)
                    )
                )
            }
            if presentation.showsWantToTryBadge {
                container.addSubview(
                    createStateBadge(
                        systemName: "bookmark.fill",
                        frame: CGRect(x: canvasSize - 18, y: 0, width: 18, height: 18)
                    )
                )
            }
            if presentation.showsFriendsBadge {
                container.addSubview(
                    createStateBadge(
                        systemName: "person.2.fill",
                        frame: CGRect(
                            x: canvasSize - 18,
                            y: canvasSize - 18,
                            width: 18,
                            height: 18
                        )
                    )
                )
            }
            return container
        }

        private func createForYouPin(size: CGFloat) -> UIView {
            let container = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            container.backgroundColor = UIColor(Color.mugshotSage)
            container.layer.cornerRadius = size / 2
            container.layer.borderWidth = 2
            container.layer.borderColor = UIColor(Color.foamWhite).cgColor
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = 0.18
            container.layer.shadowRadius = 5
            container.layer.shadowOffset = CGSize(width: 0, height: 3)

            let imageView = UIImageView(image: UIImage(systemName: "sparkles"))
            imageView.tintColor = UIColor(Color.foamWhite)
            imageView.contentMode = .scaleAspectFit
            imageView.frame = CGRect(x: 10, y: 10, width: size - 20, height: size - 20)
            container.addSubview(imageView)
            return container
        }

        private func createDefaultPin(
            size: CGFloat,
            presentation: MapPinPresentation
        ) -> UIView {
            let pinView = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            pinView.backgroundColor = pinColor(presentation.ratingBand)
            pinView.layer.cornerRadius = size / 2
            pinView.layer.borderWidth = 2
            pinView.layer.borderColor = UIColor.white.cgColor

            if let scoreText = presentation.scoreText {
                pinView.addSubview(
                    createScoreLabel(
                        text: scoreText,
                        frame: pinView.bounds,
                        band: presentation.ratingBand,
                        fontSize: 12
                    )
                )
            } else {
                let imageView = UIImageView(image: UIImage(systemName: "cup.and.saucer.fill"))
                imageView.tintColor = foregroundColor(presentation.ratingBand)
                imageView.contentMode = .scaleAspectFit
                imageView.frame = pinView.bounds.insetBy(dx: 9, dy: 9)
                pinView.addSubview(imageView)
            }
            return pinView
        }

        private func createFriendPin(
            size: CGFloat,
            presentation: MapPinPresentation
        ) -> UIView {
            let container = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            let ratingCircle = UIView(frame: CGRect(x: 1, y: 6, width: 40, height: 40))
            ratingCircle.backgroundColor = pinColor(presentation.ratingBand)
            ratingCircle.layer.cornerRadius = 20
            ratingCircle.layer.borderWidth = 2
            ratingCircle.layer.borderColor = UIColor.white.cgColor

            if let scoreText = presentation.scoreText {
                ratingCircle.addSubview(
                    createScoreLabel(
                        text: scoreText,
                        frame: CGRect(x: 0, y: 6, width: 40, height: 22),
                        band: presentation.ratingBand,
                        fontSize: 12
                    )
                )
                let friendsGlyph = UIImageView(image: UIImage(systemName: "person.2.fill"))
                friendsGlyph.tintColor = foregroundColor(presentation.ratingBand)
                friendsGlyph.contentMode = .scaleAspectFit
                friendsGlyph.frame = CGRect(x: 14, y: 28, width: 12, height: 8)
                ratingCircle.addSubview(friendsGlyph)
            } else {
                let friendsGlyph = UIImageView(image: UIImage(systemName: "person.2.fill"))
                friendsGlyph.tintColor = foregroundColor(presentation.ratingBand)
                friendsGlyph.contentMode = .scaleAspectFit
                friendsGlyph.frame = ratingCircle.bounds.insetBy(dx: 10, dy: 12)
                ratingCircle.addSubview(friendsGlyph)
            }

            container.addSubview(ratingCircle)
            if presentation.friendCount > 0 {
                let countBadge = UILabel(frame: CGRect(x: 29, y: 0, width: 19, height: 19))
                countBadge.text = presentation.friendCount > 9
                    ? "9+"
                    : "\(presentation.friendCount)"
                countBadge.font = .systemFont(ofSize: 9, weight: .bold)
                countBadge.textColor = UIColor(Color.espressoBrown)
                countBadge.textAlignment = .center
                countBadge.backgroundColor = UIColor(Color.foamWhite)
                countBadge.layer.cornerRadius = 9.5
                countBadge.layer.masksToBounds = true
                countBadge.layer.borderWidth = 1
                countBadge.layer.borderColor = UIColor(Color.mugshotSage.opacity(0.35)).cgColor
                container.addSubview(countBadge)
            }
            return container
        }
        
        private func createHeartPin(
            size: CGFloat,
            presentation: MapPinPresentation
        ) -> UIView {
            let containerView = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            containerView.backgroundColor = .clear
            let heartImageView = UIImageView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            heartImageView.image = UIImage(systemName: "heart.fill")
            heartImageView.tintColor = pinColor(presentation.ratingBand)
            heartImageView.contentMode = .scaleAspectFit
            containerView.addSubview(heartImageView)

            if let scoreText = presentation.scoreText {
                containerView.addSubview(
                    createScoreLabel(
                        text: scoreText,
                        frame: CGRect(x: 0, y: size * 0.26, width: size, height: size * 0.42),
                        band: presentation.ratingBand,
                        fontSize: 10
                    )
                )
            }
            return containerView
        }
        
        private func createBookmarkPin(
            size: CGFloat,
            presentation: MapPinPresentation
        ) -> UIView {
            let containerView = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            containerView.backgroundColor = .clear
            let bookmarkImageView = UIImageView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            bookmarkImageView.image = UIImage(systemName: "bookmark.fill")
            bookmarkImageView.tintColor = pinColor(presentation.ratingBand)
            bookmarkImageView.contentMode = .scaleAspectFit
            containerView.addSubview(bookmarkImageView)

            if let scoreText = presentation.scoreText {
                containerView.addSubview(
                    createScoreLabel(
                        text: scoreText,
                        frame: CGRect(x: 0, y: size * 0.18, width: size, height: size * 0.44),
                        band: presentation.ratingBand,
                        fontSize: 10
                    )
                )
            }
            return containerView
        }

        private func createScoreLabel(
            text: String,
            frame: CGRect,
            band: MapPinRatingBand,
            fontSize: CGFloat
        ) -> UILabel {
            let scoreLabel = UILabel(frame: frame)
            scoreLabel.text = text
            scoreLabel.font = .systemFont(ofSize: fontSize, weight: .bold)
            scoreLabel.textColor = foregroundColor(band)
            scoreLabel.textAlignment = .center
            scoreLabel.adjustsFontSizeToFitWidth = true
            scoreLabel.minimumScaleFactor = 0.82
            return scoreLabel
        }

        private func createStateBadge(systemName: String, frame: CGRect) -> UIView {
            let badge = UIView(frame: frame)
            badge.backgroundColor = UIColor(Color.foamWhite)
            badge.layer.cornerRadius = frame.width / 2
            badge.layer.borderWidth = 1.5
            badge.layer.borderColor = UIColor.white.cgColor
            badge.layer.shadowColor = UIColor.black.cgColor
            badge.layer.shadowOpacity = 0.14
            badge.layer.shadowRadius = 2
            badge.layer.shadowOffset = CGSize(width: 0, height: 1)

            let imageView = UIImageView(image: UIImage(systemName: systemName))
            imageView.tintColor = UIColor(Color.espressoBrown)
            imageView.contentMode = .scaleAspectFit
            imageView.frame = badge.bounds.insetBy(dx: 4, dy: 4)
            badge.addSubview(imageView)
            return badge
        }

        private func pinColor(_ band: MapPinRatingBand) -> UIColor {
            UIColor(band.color)
        }

        private func foregroundColor(_ band: MapPinRatingBand) -> UIColor {
            band.usesDarkForeground
                ? UIColor(Color.espressoBrown)
                : UIColor(Color.foamWhite)
        }

        private func aggregateContents(
            in annotation: MKAnnotation
        ) -> (cafes: [Cafe], summary: AdaptiveMapClusterSummary) {
            let annotations: [MKAnnotation]
            if let cluster = annotation as? MKClusterAnnotation {
                annotations = cluster.memberAnnotations
            } else {
                annotations = [annotation]
            }

            var cafes: [Cafe] = []
            var summaries: [AdaptiveMapClusterSummary] = []
            for member in annotations {
                if let cafeAnnotation = member as? CafeAnnotation {
                    let cafe = cafeAnnotation.cafe
                    cafes.append(cafe)
                    summaries.append(
                        .make(
                            cafes: [cafe],
                            scores: parent.pinScores,
                            friendCounts: parent.friendCounts
                        )
                    )
                } else if let placeAnnotation = member as? PlaceAggregateAnnotation {
                    cafes.append(contentsOf: placeAnnotation.aggregate.cafes)
                    summaries.append(placeAnnotation.aggregate.summary)
                }
            }

            var seenIDs: Set<UUID> = []
            let uniqueCafes = cafes.filter { seenIDs.insert($0.id).inserted }
            return (
                uniqueCafes,
                .merging(summaries)
            )
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let annotation = view.annotation else { return }
            defer { mapView.deselectAnnotation(annotation, animated: false) }

            if let cafeAnnotation = annotation as? CafeAnnotation {
                parent.onCafeTap(cafeAnnotation.cafe)
                return
            }

            if annotation is MKClusterAnnotation || annotation is PlaceAggregateAnnotation {
                let contents = aggregateContents(in: annotation)
                zoomIntoAggregate(
                    cafes: contents.cafes,
                    in: mapView
                )
            }
        }

        private func zoomIntoAggregate(
            cafes: [Cafe],
            in mapView: MKMapView
        ) {
            guard !cafes.isEmpty else { return }
            let validCoordinates = cafes.compactMap(\.location)
            guard let firstCoordinate = validCoordinates.first else { return }

            let latitudeRange = validCoordinates.map(\.latitude)
            let longitudeRange = validCoordinates.map(\.longitude)
            let latitudeDelta = (latitudeRange.max() ?? firstCoordinate.latitude)
                - (latitudeRange.min() ?? firstCoordinate.latitude)
            let longitudeDelta = (longitudeRange.max() ?? firstCoordinate.longitude)
                - (longitudeRange.min() ?? firstCoordinate.longitude)
            let tapAction = AdaptiveMapClusterTapPolicy.action(
                cafeCount: cafes.count,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                cameraSpan: mapView.region.span
            )

            if tapAction == .showList {
                parent.onClusterListRequested(cafes)
                UIAccessibility.post(
                    notification: .announcement,
                    argument: "Showing \(cafes.count) overlapping cafes"
                )
                return
            }

            let center = CLLocationCoordinate2D(
                latitude: ((latitudeRange.min() ?? firstCoordinate.latitude)
                    + (latitudeRange.max() ?? firstCoordinate.latitude)) / 2,
                longitude: ((longitudeRange.min() ?? firstCoordinate.longitude)
                    + (longitudeRange.max() ?? firstCoordinate.longitude)) / 2
            )
            let targetRegion = MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(
                    latitudeDelta: min(max(latitudeDelta * 2.4, 0.012), 45),
                    longitudeDelta: min(max(longitudeDelta * 2.4, 0.012), 45)
                )
            )
            mapView.setRegion(targetRegion, animated: true)
            UIAccessibility.post(
                notification: .announcement,
                argument: "Zooming in to explore \(cafes.count) \(cafes.count == 1 ? "cafe" : "cafes")"
            )
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            isCameraChanging = true
            cameraSourceRegion = parent.region
            var isUserInitiated = false
            for view in mapView.subviews {
                for gesture in view.gestureRecognizers ?? []
                where gesture.state == .began || gesture.state == .changed {
                    isUserInitiated = true
                    break
                }
                if isUserInitiated { break }
            }
            cameraChangeWasUserInitiated = isUserInitiated
            cameraSettledWorkItem?.cancel()
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            updatePinStyles(in: mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let updatedRegion = mapView.region
            let wasUserInitiated = cameraChangeWasUserInitiated
            cameraChangeWasUserInitiated = false
            cameraSettledWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self, weak mapView] in
                guard let self, let mapView else { return }
                self.isCameraChanging = false

                if let queuedRegion = self.queuedExternalRegion {
                    self.queuedExternalRegion = nil
                    self.cameraSourceRegion = nil
                    mapView.setRegion(queuedRegion, animated: true)
                    return
                }

                self.cameraSourceRegion = nil
                self.reconcileAnnotations(in: mapView)
                guard abs(self.parent.region.center.latitude - updatedRegion.center.latitude) > 0.000_001
                        || abs(self.parent.region.center.longitude - updatedRegion.center.longitude) > 0.000_001
                        || abs(self.parent.region.span.latitudeDelta - updatedRegion.span.latitudeDelta) > 0.000_001
                        || abs(self.parent.region.span.longitudeDelta - updatedRegion.span.longitudeDelta) > 0.000_001 else {
                    return
                }

                // MapKit can invoke this delegate while SwiftUI is updating the
                // representable. The debounce also avoids rebuilding semantic
                // aggregates during every frame of a rapid pan or pinch.
                self.parent.region = updatedRegion
                if wasUserInitiated {
                    self.parent.onUserRegionChange(updatedRegion)
                }
            }
            cameraSettledWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
        }

        func mapView(
            _ mapView: MKMapView,
            didChange mode: MKUserTrackingMode,
            animated: Bool
        ) {
            guard parent.trackingMode != mode else { return }
            DispatchQueue.main.async {
                self.parent.trackingMode = mode
            }
        }
    }
}

// MARK: - Adaptive Map Annotations

final class CafeAnnotation: NSObject, MKAnnotation {
    let cafe: Cafe
    var coordinate: CLLocationCoordinate2D {
        cafe.location ?? CLLocationCoordinate2D()
    }
    
    init(cafe: Cafe) {
        self.cafe = cafe
        super.init()
    }
}

final class PlaceAggregateAnnotation: NSObject, MKAnnotation {
    let aggregate: AdaptiveMapPlaceAggregate
    var coordinate: CLLocationCoordinate2D { aggregate.coordinate }

    init(aggregate: AdaptiveMapPlaceAggregate) {
        self.aggregate = aggregate
        super.init()
    }
}

private enum MugshotAggregateStyle {
    case cluster
    case place
}

private final class MugshotAggregateAnnotationView: MKAnnotationView {
    private let backgroundView = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let activityStack = UIStackView()
    private var onShowList: (() -> Void)?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        isEnabled = true
        isUserInteractionEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = .button

        backgroundView.layer.borderWidth = 1.5
        backgroundView.layer.shadowColor = UIColor.black.cgColor
        backgroundView.layer.shadowOpacity = 0.13
        backgroundView.layer.shadowRadius = 5
        backgroundView.layer.shadowOffset = CGSize(width: 0, height: 3)
        addSubview(backgroundView)

        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = UIColor(Color.espressoBrown)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.75
        backgroundView.addSubview(titleLabel)

        subtitleLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        subtitleLabel.textColor = UIColor(Color.secondaryText)
        subtitleLabel.textAlignment = .center
        subtitleLabel.adjustsFontSizeToFitWidth = true
        subtitleLabel.minimumScaleFactor = 0.75
        backgroundView.addSubview(subtitleLabel)

        activityStack.axis = .horizontal
        activityStack.alignment = .center
        activityStack.spacing = 3
        backgroundView.addSubview(activityStack)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onShowList = nil
        accessibilityCustomActions = nil
        activityStack.arrangedSubviews.forEach {
            activityStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
    }

    func configure(
        title: String,
        subtitle: String,
        summary: AdaptiveMapClusterSummary,
        style: MugshotAggregateStyle,
        accessibilityLabel: String,
        onShowList: @escaping () -> Void
    ) {
        self.onShowList = onShowList
        self.accessibilityLabel = accessibilityLabel
        accessibilityHint = "Double tap to zoom in. Use the actions menu to show these cafes in a list."
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(
                name: "Show cafes in list",
                actionHandler: { [weak self] _ in
                    self?.onShowList?()
                    return self?.onShowList != nil
                }
            )
        ]

        titleLabel.text = title
        subtitleLabel.text = subtitle
        activityStack.arrangedSubviews.forEach {
            activityStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        addActivityIcon(systemName: "heart.fill", count: summary.favoriteCount)
        addActivityIcon(systemName: "bookmark.fill", count: summary.wantToTryCount)
        addActivityIcon(systemName: "person.2.fill", count: summary.friendCafeCount)

        let size: CGSize
        switch style {
        case .cluster:
            size = CGSize(width: 84, height: 52)
            backgroundView.backgroundColor = UIColor(Color.foamWhite)
            backgroundView.layer.cornerRadius = 26
        case .place:
            size = CGSize(width: 112, height: 52)
            backgroundView.backgroundColor = UIColor(Color.creamWhite)
            backgroundView.layer.cornerRadius = 15
        }
        backgroundView.layer.borderColor = UIColor(Color.mugshotSage.opacity(0.68)).cgColor
        frame = CGRect(origin: .zero, size: size)
        backgroundView.frame = bounds
        centerOffset = CGPoint(x: 0, y: -size.height / 2)

        let hasActivity = !activityStack.arrangedSubviews.isEmpty
        titleLabel.frame = CGRect(x: 8, y: 7, width: size.width - 16, height: 18)
        if hasActivity {
            subtitleLabel.frame = CGRect(x: 8, y: 27, width: size.width * 0.56, height: 14)
            activityStack.frame = CGRect(
                x: size.width * 0.58,
                y: 28,
                width: size.width * 0.34,
                height: 12
            )
        } else {
            subtitleLabel.frame = CGRect(x: 8, y: 28, width: size.width - 16, height: 14)
            activityStack.frame = .zero
        }
        accessibilityIdentifier = style == .cluster ? "map.cluster" : "map.place"
    }

    private func addActivityIcon(systemName: String, count: Int) {
        guard count > 0 else { return }
        let icon = UIImageView(image: UIImage(systemName: systemName))
        icon.tintColor = UIColor(Color.mugshotSage)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 11),
            icon.heightAnchor.constraint(equalToConstant: 11)
        ])
        activityStack.addArrangedSubview(icon)
    }
}


// MARK: - Ratings Legend

struct RatingsLegend: View {
    let showsFriendContext: Bool
    @State private var showingKey = false

    private var title: String { showsFriendContext ? "Friends’ ratings" : "Your ratings" }
    private let tip = "Tap a pin to see its source and evidence."

    var body: some View {
        ViewThatFits {
            inlineKey.fixedSize()
            Button { showingKey = true } label: {
                Label("Ratings", systemImage: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .frame(minHeight: 48)
                    .background(Color.foamWhite, in: Capsule())
                    .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint("Explains pin colors and saved places")
            .accessibilityIdentifier("map.legend.details")
        }
        .frame(maxWidth: 460)
        .sheet(isPresented: $showingKey) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(title)
                            .font(.system(.title2, design: .serif))
                            .accessibilityAddTraits(.isHeader)
                        entries
                        Text(tip)
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                    }
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .background(Color.creamWhite)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    MugshotToolbarAction(placement: .cancellationAction) {
                        Button("Done") { showingKey = false }
                    }
                }
            }
        }
    }

    private var inlineKey: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) { entries }
                .font(.caption.weight(.medium))

            Text(tip)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.roastBrown)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cardStyle(radius: DesignSystem.Radius.heroCard)
    }

    @ViewBuilder
    private var entries: some View {
        LegendItem(color: .mapPinHigh, text: "≥ 4.0", label: "High", value: "4.0 or higher")
        LegendItem(color: .mapPinMiddle, text: "3.0–3.9", label: "Mid", value: "3.0 to 3.9")
        LegendItem(color: .mapPinLow, text: "< 3.0", label: "Low", value: "Below 3.0")
        LegendItem(icon: "bookmark.fill", color: .mugshotSageText, text: "Want to try", label: "Want to try")
    }
}

private struct LegendItem: View {
    var icon = "circle.fill"
    let color: Color
    let text: String
    let label: String
    var value = ""

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color)
            Text(text)
        }
        .accessibilityRepresentation {
            Text(label).accessibilityValue(value)
        }
    }
}

// MARK: - Location Banner

struct LocationBanner: View {
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let row = textSize >= .xxLarge && !textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        row {
            VStack(alignment: .leading, spacing: 4) {
                if textSize.isAccessibilitySize {
                    Text("Location off")
                        .font(.caption.weight(.semibold))
                        .accessibilityLabel("Location access is off")
                        .accessibilityHint("Search by cafe, neighborhood or city.")
                } else {
                    Text("Location access is off")
                        .font(.subheadline.weight(.semibold))
                    Text("Search by cafe, neighborhood or city.")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(textSize.isAccessibilitySize ? 1 : 0)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text("Settings").fixedSize()
                    Image(systemName: "gearshape")
                }
                .font((textSize.isAccessibilitySize ? Font.caption : .subheadline).weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityHint("Opens Mugshot in Settings")
        }
        .foregroundStyle(Color.espressoBrown)
        .padding(12)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .overlay {
            RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine)
        }
    }
}

// MARK: - My Location Button

struct MyLocationButton: View {
    @ObservedObject var locationManager: LocationManager
    @Binding var region: MKCoordinateRegion
    @Binding var trackingMode: MKUserTrackingMode
    var onRequestLocation: () -> Void = {}
    var onUseManualSearch: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var showMessage = false
    @State private var showLocationEducation = false
    @ScaledMetric(relativeTo: .caption) private var feedbackLineHeight: CGFloat = 20
    private let unavailableMessage = "Your location is unavailable. Try searching instead."

    var body: some View {
        ZStack(alignment: .trailing) {
            if showMessage {
                ViewThatFits(in: .horizontal) {
                    Text(unavailableMessage).fixedSize()
                    Text("Search instead").fixedSize()
                    Text("Use search")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.espressoBrown)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
                .padding(.leading, 16)
                .padding(.trailing, 56)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityRepresentation { Text(unavailableMessage) }
                .allowsHitTesting(false)
            }

            Button(action: {
                let status = locationManager.authorizationStatus
                
                if status == .authorizedWhenInUse || status == .authorizedAlways {
                    // Request fresh location update
                    locationManager.requestCurrentLocation()
                    
                    // Try to get current location
                    if let location = locationManager.getCurrentLocation() {
                        withAnimation((motionOverride ?? systemReduceMotion) ? nil : DesignSystem.Motion.base) {
                            region = MKCoordinateRegion(
                                center: location.coordinate,
                                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                            )
                            trackingMode = .follow
                        }
                        showMessage = false
                    } else {
                        // Honor this tap when the one-shot fix arrives. Passive
                        // location updates must leave a fitted Saved map alone.
                        onRequestLocation()
                        showMessage = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation((motionOverride ?? systemReduceMotion) ? nil : DesignSystem.Motion.base) {
                                showMessage = false
                            }
                        }
                    }
                } else {
                    if status == .notDetermined {
                        showLocationEducation = true
                        return
                    }
                    showMessage = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        withAnimation((motionOverride ?? systemReduceMotion) ? nil : DesignSystem.Motion.base) {
                            showMessage = false
                        }
                    }
                }
            }) {
                Image(systemName: trackingMode == .none ? "location.fill" : "location.north.line.fill")
                    .font(.system(size: 18))
                    .foregroundColor(trackingMode == .none ? .espressoBrown : .mugshotSageText)
                    .frame(width: 48, height: 48)
                    .background(Color.foamWhite, in: Circle())
                    .contentShape(Circle())
                    .shadow(color: DesignSystem.cardShadow.color, radius: 8, y: 3)
            }
            .layoutPriority(1)
            .accessibilityLabel(trackingMode == .none ? "Center on my location" : "Following my location")
        }
        // Keep the control stationary while a larger caption appears or expires.
        .frame(maxWidth: .infinity, minHeight: max(48, feedbackLineHeight), alignment: .trailing)
        .sheet(isPresented: $showLocationEducation) {
            LocationPermissionEducationSheet(
                onContinue: {
                    showLocationEducation = false
                    onRequestLocation()
                    locationManager.requestLocationPermission()
                },
                onUseSearch: {
                    showLocationEducation = false
                    onUseManualSearch()
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct LocationPermissionEducationSheet: View {
    let onContinue: () -> Void
    let onUseSearch: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Find cafes around you")
                    .mugshotDisplay(size: 25)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                Text("Allow location access to center the map on you. You can also search by cafe, neighborhood or city without sharing your location.")
                    .font(.body)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onContinue) {
                    Text("Use my location").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())

                Button(action: onUseSearch) {
                    Text("Search manually")
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: 480)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.creamWhite)
    }
}

@ViewBuilder
private func mapScoreLabel(_ score: MapPinScore, textSize: DynamicTypeSize) -> some View {
    if textSize.isAccessibilitySize {
        Text(score.accessibilityLabel)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.mugshotSageText)
            .fixedSize(horizontal: false, vertical: true)
    } else {
        MugshotRatingBadge(score: score.value, label: score.sourceLabel)
            .accessibilityLabel(score.accessibilityLabel)
    }
}

private struct FriendCafePeekSheet: View {
    let cafe: Cafe
    let pinScore: MapPinScore?
    let friends: [DiscoveryCafeFriend]
    let onDismiss: () -> Void
    let onRevealCafe: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(textSize.isAccessibilitySize ? "Friends here" : "Friends who logged a sip here")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close friend cafe preview")
            }
            .contentShape(Rectangle())
            .gesture(revealGesture)

            ViewThatFits(in: .vertical) {
                details
                    .fixedSize(horizontal: false, vertical: true)
                    .gesture(revealGesture)
                ScrollView { details }
                    .accessibilityIdentifier("map.friend.info")
            }
            .frame(maxHeight: textSize.isAccessibilitySize ? 390 : 258, alignment: .top)

            Button(action: onRevealCafe) {
                Group {
                    if textSize.isAccessibilitySize {
                        Text("Cafe details")
                    } else {
                        Label("Swipe up or tap for cafe details", systemImage: "chevron.up")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.mugshotMint, in: Capsule())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Swipe up or tap for cafe details")
            .simultaneousGesture(revealGesture)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: 500)
        .cardStyle(radius: DesignSystem.Radius.heroCard)
        .padding(.horizontal, 12)
        .padding(.bottom, 94)
    }

    private var revealGesture: some Gesture {
        DragGesture(minimumDistance: 18).onEnded { value in
            if value.translation.height < -50 { onRevealCafe() }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cafe.consumerDisplayName)
                .mugshotDisplay(size: 23)
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let pinScore {
                let row = textSize >= .xLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 12))
                row {
                    mapScoreLabel(pinScore, textSize: textSize)
                    Text(pinScore.evidenceDescription)
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(friends) { friend in
                        VStack(spacing: 4) {
                            MugshotAvatar(name: friend.displayName, size: 44, imageURL: friend.avatarURL)
                            Text(friend.displayName)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.espressoBrown)
                            Text("\(friend.sipCount) \(friend.sipCount == 1 ? "sip" : "sips")")
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        }
                        .multilineTextAlignment(.center)
                        .frame(width: textSize.isAccessibilitySize ? 220 : 124)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(friend.displayName), \(friend.sipCount) \(friend.sipCount == 1 ? "sip" : "sips")")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
/// Independent presentations. Dispatches no location, friend, or database requests.
struct MapControlsPreview: View {
    private let cafe = Cafe(
        name: "The Archive Coffee Bar Inside the Museum of Contemporary Craft",
        address: "150 Market Street, Mezzanine Level"
    )
    private let score = MapPinScore(
        value: 4.5, source: .sip, audience: .friends, ratedCafeSessionCount: 0,
        physicalSessionCount: 3, sipCount: 4, contributorCount: 2, relationshipStage: .unrated
    )
    private let friends = ["Jordan McKenzie", "Owen Rivera"].map {
        DiscoveryCafeFriend(userID: UUID(), displayName: $0, username: "sample", avatarURL: nil,
                            averageRating: 4.5, sipCount: 2)
    }
    @State private var action: String?

    var body: some View {
        if let action {
            Text(action)
        } else if ProcessInfo.processInfo.arguments.contains("--cluster-list") {
            MapClusterCafeListSheet(cafes: [Cafe(name: "Juniper"), cafe], pinScores: [cafe.id: score]) {
                action = $0.name
            }
        } else {
            VStack {
                Spacer()
                FriendCafePeekSheet(
                    cafe: cafe, pinScore: score, friends: friends,
                    onDismiss: { action = "Closed" }, onRevealCafe: { action = "Opened" }
                )
            }
            .background(Color.creamWhite)
        }
    }
}
#endif

// MARK: - Cafe Detail Sheet

struct CafeDetailSheet: View {
    let cafe: Cafe
    @ObservedObject var dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @Binding var isPresented: Bool
    let initialPinScore: MapPinScore?
    var onLogVisitRequested: ((Cafe) -> Void)? = nil // Optional closure for navigation
    var onAuthenticationRequired: ((_ title: String, _ message: String) -> Void)? = nil
    @State private var showLogVisit = false
    @State private var showFullDetails = false
    @State private var selectedVisit: Visit?
    @State private var isSyncingCafeState = false
    @State private var cafeStateError: String?
    @State private var remoteVisits: [RemoteVisitSummary] = []
    @State private var isLoadingRemoteVisits = false
    @State private var remoteVisitError: String?
    @State private var selectedRemoteVisit: RemoteVisitSummary?
    @State private var cafeExperienceSummary: RemoteCafeExperienceSummary?
    
    // Get current cafe state from dataManager to reflect real-time changes
    var currentCafe: Cafe? {
        dataManager.getCafe(id: cafe.id)
    }
    
    var displayCafe: Cafe {
        currentCafe ?? cafe
    }
    
    var visits: [Visit] {
        dataManager.getVisitsForCafe(cafe.id)
    }

    private var displayedVisitCount: Int {
        let legacyRemoteCount = remoteVisits.filter { $0.visit.cafeSessionID == nil }.count
        if let cafeExperienceSummary {
            return cafeExperienceSummary.physicalSessionCount + legacyRemoteCount
        }
        return max(displayCafe.visitCount, visits.count, remoteVisits.count)
    }

    private var displayedCafeScore: Double? {
        cafeExperienceSummary?.averageCafeRating
    }

    private var displayedSipScore: Double? {
        if !remoteVisits.isEmpty {
            return MapPinScoreResolver.sessionBalancedSipScore(
                remoteVisits.map {
                    MapSipScoreSeed(
                        overallScore: $0.visit.overallScore,
                        cafeSessionID: $0.visit.cafeSessionID
                    )
                },
                audience: .personal
            )?.value
        }
        return MapPinScoreResolver.sessionBalancedSipScore(
            visits.map {
                MapSipScoreSeed(
                    overallScore: $0.overallScore,
                    cafeSessionID: $0.cafeSessionID
                )
            },
            audience: .personal
        )?.value
    }

    private var displayedPinScore: MapPinScore? {
        let sipSeeds: [MapSipScoreSeed]
        if !remoteVisits.isEmpty {
            sipSeeds = remoteVisits.map {
                MapSipScoreSeed(
                    overallScore: $0.visit.overallScore,
                    cafeSessionID: $0.visit.cafeSessionID,
                    mugshotScore: $0.v3FeedProjection?.mugshotScore
                )
            }
        } else {
            sipSeeds = visits.map {
                MapSipScoreSeed(
                    overallScore: $0.overallScore,
                    cafeSessionID: $0.cafeSessionID,
                    mugshotScore: $0.v3Reflection?.mugshotScore
                )
            }
        }
        return MapPinScoreResolver.resolve(
            sips: sipSeeds,
            cafeSummary: cafeExperienceSummary,
            audience: .personal
        ) ?? initialPinScore
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.espressoBrown.opacity(0.2))
                .frame(width: 54, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 8)

            HStack(alignment: .top, spacing: 12) {
                cafeIdentityBlock

                Button {
                    withAnimation {
                        isPresented = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.espressoBrown.opacity(0.48))
                        .frame(width: 36, height: 36)
                }
                .accessibilityIdentifier("map.cafeDetail.close")
                .accessibilityLabel("Close cafe card")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    mapSheetPrimaryAction

                    mapSheetRelationship

                    if let cafeStateError {
                        Text(cafeStateError)
                            .font(.system(size: 12))
                            .foregroundColor(.red.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    
                    mapSheetRecentVisits

                    mapSheetUtilities
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        }
        .background(Color.creamWhite)
        .clipShape(RoundedCorner(radius: DesignSystem.Radius.sheet, corners: [.topLeft, .topRight]))
        .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: -6)
        .frame(maxHeight: UIScreen.main.bounds.height * 0.75)
        .sheet(isPresented: $showLogVisit) {
            LogVisitView(dataManager: dataManager, preselectedCafe: cafe)
        }
        .sheet(isPresented: $showFullDetails) {
            CafeDetailView(
                cafe: cafe,
                dataManager: dataManager,
                onLogVisitRequested: onLogVisitRequested,
                onAuthenticationRequired: onAuthenticationRequired
            )
        }
        .navigationDestination(
            isPresented: Binding(
                get: { selectedVisit != nil },
                set: { if !$0 { selectedVisit = nil } }
            )
        ) {
            if let visit = selectedVisit {
                VisitDetailView(visit: visit, dataManager: dataManager)
            }
        }
        .navigationDestination(
            isPresented: Binding(
                get: { selectedRemoteVisit != nil },
                set: { if !$0 { selectedRemoteVisit = nil } }
            )
        ) {
            if let visit = selectedRemoteVisit {
                RemoteVisitDetailView(
                    visitId: visit.id,
                    initialSummary: visit,
                    currentUserId: authModel.authenticatedUser?.id,
                    dataManager: dataManager,
                    onAuthenticationRequired: onAuthenticationRequired
                )
            }
        }
        .task(id: displayCafe.remoteCafeId) {
            await loadRemoteCafeVisits()
        }
    }

    private var cafeIdentityBlock: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(displayCafe.consumerDisplayName)
                .mugshotDisplay(size: 25)
                .foregroundColor(.espressoBrown)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if !displayCafe.address.isEmpty {
                Label(displayCafe.address, systemImage: "mappin.circle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(.tertiaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if displayCafe.isFavorite {
                    mapSheetPill("Favorite", systemImage: "heart.fill")
                }

                if displayCafe.wantToTry {
                    mapSheetPill("Want to Try", systemImage: "bookmark.fill")
                }

                if let category = displayCafe.consumerPlaceCategory {
                    mapSheetPill(category, systemImage: "tag.fill")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mapSheetStats: some View {
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]
        return LazyVGrid(columns: columns, spacing: 10) {
            mapSheetStatCard(
                title: "Cafe average",
                value: displayedCafeScore.map { String(format: "%.1f", $0) } ?? "Not rated",
                systemImage: "storefront.fill"
            )

            mapSheetStatCard(
                title: "Cafe visits",
                value: "\(displayedVisitCount)",
                systemImage: "mappin.and.ellipse"
            )

            mapSheetStatCard(
                title: "Sip average",
                value: displayedSipScore.map { String(format: "%.1f", $0) } ?? "Unrated",
                systemImage: "star.fill"
            )

            mapSheetStatCard(
                title: "Sips logged",
                value: "\(max(visits.count, remoteVisits.count))",
                systemImage: "cup.and.saucer.fill"
            )
        }
    }

    private var mapSheetPrimaryAction: some View {
        Button {
            if let onLogVisit = onLogVisitRequested {
                onLogVisit(displayCafe)
            } else {
                showLogVisit = true
            }
        } label: {
            Label("Log a Sip", systemImage: "plus.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
    }

    private var mapSheetRelationship: some View {
        VStack(alignment: .leading, spacing: 12) {
            MugshotSectionTitle(
                title: visits.isEmpty ? "Your relationship" : "Your history",
                subtitle: relationshipSubtitle
            )
            if let displayedPinScore {
                mapSheetPinEvidence(displayedPinScore)
            }
            mapSheetStats
            if displayCafe.isFavorite || displayCafe.wantToTry {
                HStack(spacing: 8) {
                    if displayCafe.isFavorite {
                        mapSheetPill("Favorite", systemImage: "heart.fill")
                    }
                    if displayCafe.wantToTry {
                        mapSheetPill("Want to Try", systemImage: "bookmark.fill")
                    }
                }
            }
        }
        .padding(14)
        .background(Color.sandBeige.opacity(0.4), in: RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
    }

    private func mapSheetPinEvidence(_ score: MapPinScore) -> some View {
        HStack(spacing: 12) {
            MugshotRatingBadge(score: score.value, label: score.sourceLabel)
                .accessibilityLabel(score.accessibilityLabel)

            VStack(alignment: .leading, spacing: 3) {
                Text(score.pinUseTitle)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.espressoBrown)
                Text(score.evidenceDescription)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(11)
        .background(Color.foamWhite.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var relationshipSubtitle: String {
        if let mostRecent = visits.max(by: { $0.createdAt < $1.createdAt }) {
            return "Last remembered \(mostRecent.createdAt.formatted(date: .abbreviated, time: .omitted))"
        }
        if displayCafe.wantToTry {
            return "Saved for a future coffee run"
        }
        if displayCafe.isFavorite {
            return "One of your favorite cafes"
        }
        return "New to you — remember a sip or save it for later"
    }

    private var mapSheetUtilities: some View {
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]

        return VStack(alignment: .leading, spacing: 12) {
            MugshotSectionTitle(title: "Cafe actions")
            LazyVGrid(columns: columns, spacing: 10) {
                mapSheetActionButton(
                    title: "Favorite",
                    systemImage: displayCafe.isFavorite ? "heart.fill" : "heart",
                    isSelected: displayCafe.isFavorite,
                    action: toggleFavorite
                )
                .disabled(isSyncingCafeState)

                mapSheetActionButton(
                    title: "Want to Try",
                    systemImage: displayCafe.wantToTry ? "bookmark.fill" : "bookmark",
                    isSelected: displayCafe.wantToTry,
                    action: toggleWantToTry
                )
                .disabled(isSyncingCafeState)

                mapSheetActionButton(
                    title: "Details",
                    systemImage: "list.bullet.rectangle",
                    isSelected: false
                ) {
                    showFullDetails = true
                }

                mapSheetActionButton(
                    title: "Directions",
                    systemImage: "location.north.circle",
                    isSelected: false,
                    action: openInMaps
                )
            }
        }
    }

    @ViewBuilder
    private var mapSheetRecentVisits: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent sips")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.espressoBrown)

            if isLoadingRemoteVisits && remoteVisits.isEmpty && visits.isEmpty {
                MugshotLoadingState(layout: .journal, count: 2, label: "Loading cafe visits")
            } else if remoteVisits.isEmpty && visits.isEmpty {
                VStack(spacing: 9) {
                    MugsyModelView(
                        configuration: MugsySceneResolver.cafePhoto(
                            stableID: displayCafe.id.uuidString,
                            origin: .map,
                            isFavorite: displayCafe.isFavorite,
                            wantToTry: displayCafe.wantToTry,
                            hasVisited: false
                        ).configuration
                    )
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)

                    Text("No sips here yet")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.espressoBrown)

                    Text("Log a sip here to add it to your journal.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .padding(.horizontal, 14)
                .background(Color.sandBeige.opacity(0.58))
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
                if let remoteVisitError {
                    Text(remoteVisitError)
                        .font(.system(size: 11))
                        .foregroundColor(.tertiaryText)
                }
            } else if !remoteVisits.isEmpty {
                ForEach(remoteVisits.prefix(5)) { visit in
                    Button {
                        selectedRemoteVisit = visit
                    } label: {
                        MapRemoteVisitRow(visit: visit)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ForEach(visits.prefix(5)) { visit in
                    VisitEntryRow(visit: visit)
                        .onTapGesture {
                            selectedVisit = visit
                        }
                }
            }
        }
        .padding(.top, 2)
    }

    @MainActor
    private func loadRemoteCafeVisits() async {
        guard let remoteCafeID = displayCafe.remoteCafeId else {
            remoteVisits = []
            cafeExperienceSummary = nil
            remoteVisitError = nil
            return
        }

        isLoadingRemoteVisits = true
        remoteVisitError = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            let visitService = VisitService(client: client)
            let equivalentCafes = try await CafeService(client: client)
                .fetchEquivalentCafes(to: displayCafe)
            let stitchedCafeIDs = Set(equivalentCafes.map(\.id)).union([remoteCafeID])
            if let userID = authModel.authenticatedUser?.id {
                async let visitsRequest = visitService.fetchCafeVisits(
                    cafeIds: stitchedCafeIDs,
                    userId: userID,
                    limit: 200
                )
                async let summaryRequest = CafeSessionService(client: client).fetchCafeSummary(
                    cafeID: remoteCafeID,
                    scope: .personal
                )
                let (visits, summary) = try await (visitsRequest, summaryRequest)
                remoteVisits = visits
                cafeExperienceSummary = summary
            } else {
                remoteVisits = try await visitService.fetchVisibleCafeVisits(
                    cafeIds: stitchedCafeIDs,
                    currentUserId: nil,
                    limit: 5
                )
                cafeExperienceSummary = nil
            }
            isLoadingRemoteVisits = false
        } catch is CancellationError {
            return
        } catch {
            remoteVisitError = "Community visits are unavailable right now."
            isLoadingRemoteVisits = false
        }
    }

    private func mapSheetPill(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(.roastBrown.opacity(0.78))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.sandBeige.opacity(0.58))
        .clipShape(Capsule())
    }

    private func mapSheetStatCard(title: String, value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.espressoBrown.opacity(0.58))

            Text(value)
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(.espressoBrown)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color.sandBeige.opacity(0.58))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
    }

    private func mapSheetActionButton(
        title: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.espressoBrown)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(isSelected ? Color.mugshotSage.opacity(0.34) : Color.sandBeige.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
                        .stroke(isSelected ? Color.mugshotSage : Color.clear, lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
    }

    private func toggleFavorite() {
        let nextFavorite = !displayCafe.isFavorite
        updateCafeState(isFavorite: nextFavorite, wantToTry: displayCafe.wantToTry)
    }

    private func toggleWantToTry() {
        let nextWantToTry = !displayCafe.wantToTry
        updateCafeState(isFavorite: displayCafe.isFavorite, wantToTry: nextWantToTry)
    }

    private func openInMaps() {
        guard let location = displayCafe.location else { return }

        if let mapURLString = displayCafe.mapItemURL, let url = URL(string: mapURLString) {
            UIApplication.shared.open(url)
        } else {
            let encodedName = displayCafe.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlString = "https://maps.apple.com/?ll=\(location.latitude),\(location.longitude)&q=\(encodedName)"
            if let url = URL(string: urlString) {
                UIApplication.shared.open(url)
            }
        }
    }

    private func updateCafeState(isFavorite: Bool, wantToTry: Bool) {
        let previousCafe = displayCafe
        dataManager.setCafeState(
            cafeId: previousCafe.id,
            isFavorite: isFavorite,
            wantToTry: wantToTry
        )
        if previousCafe.isFavorite != isFavorite {
            MugshotAnalytics.shared.capture(
                .cafeStateChanged(
                    state: .favorite,
                    action: isFavorite ? .added : .removed,
                    surface: .map
                )
            )
        }
        if previousCafe.wantToTry != wantToTry {
            MugshotAnalytics.shared.capture(
                .cafeStateChanged(
                    state: .wantToTry,
                    action: wantToTry ? .added : .removed,
                    surface: .map
                )
            )
        }

        guard let userId = authModel.authenticatedUser?.id else {
            return
        }

        Task {
            await saveRemoteCafeState(
                previousCafe: previousCafe,
                isFavorite: isFavorite,
                wantToTry: wantToTry,
                userId: userId
            )
        }
    }

    @MainActor
    private func saveRemoteCafeState(
        previousCafe: Cafe,
        isFavorite: Bool,
        wantToTry: Bool,
        userId: UUID
    ) async {
        isSyncingCafeState = true
        cafeStateError = nil

        do {
            let client = try SupabaseClientProvider.shared.client()
            let service = CafeStateService(client: client)
            let summary = try await service.setCafeState(
                userId: userId,
                cafe: previousCafe,
                isFavorite: isFavorite,
                wantToTry: wantToTry
            )
            dataManager.applyRemoteCafeState(summary)
            isSyncingCafeState = false
        } catch {
            dataManager.setCafeState(
                cafeId: previousCafe.id,
                isFavorite: previousCafe.isFavorite,
                wantToTry: previousCafe.wantToTry
            )
            cafeStateError = "Could not save cafe state."
            isSyncingCafeState = false
        }
    }
}

// MARK: - Visit Entry Row

private struct MapRemoteVisitRow: View {
    let visit: RemoteVisitSummary

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let photoURL = visit.visit.posterPhotoURL?.remoteTrimmedNonEmpty {
                    RemotePhotoImageView(
                        urlString: photoURL,
                        placeholderSystemName: "cup.and.saucer.fill",
                        contentMode: .fill
                    )
                } else {
                    MugsyPhotoPlaceholderView(
                        scene: MugsySceneResolver.scene(
                            for: visit.usesMugsyPhotoFallback ? .missedSipPhoto : .communitySip,
                            stableID: visit.id.uuidString
                        ),
                        style: .thumbnail,
                        photoDescription: "No sip photo"
                    )
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(visit.visit.drinkDisplayName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.espressoBrown)
                    .lineLimit(1)
                Text("\(visit.authorDisplayName) · \(visit.visit.createdAtDate.formatted(date: .abbreviated, time: .omitted))")
                    .font(.system(size: 11))
                    .foregroundColor(.tertiaryText)
                    .lineLimit(1)
                if let caption = visit.visit.caption.remoteTrimmedNonEmpty {
                    Text(caption)
                        .font(.system(size: 12))
                        .foregroundColor(.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            Label(String(format: "%.1f", visit.visit.overallScore), systemImage: "star.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.espressoBrown)
        }
        .padding(10)
        .background(Color.sandBeige.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
    }
}

struct VisitEntryRow: View {
    let visit: Visit
    
    var body: some View {
        HStack(spacing: 12) {
            PhotoThumbnailView(photoPath: visit.posterImagePath, size: 50)
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.smallCornerRadius))
            
            VStack(alignment: .leading, spacing: 5) {
                Text(visit.journalDrinkName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.espressoBrown)
                    .lineLimit(1)

                Text(visit.date, style: .date)
                    .font(.system(size: 12))
                    .foregroundColor(.espressoBrown.opacity(0.58))
                
                if !visit.caption.isEmpty {
                    Text(visit.caption)
                        .font(.system(size: 12))
                        .foregroundColor(.espressoBrown.opacity(0.68))
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(visit.overallScore > 0 ? String(format: "%.1f", visit.overallScore) : "Unrated")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundColor(.espressoBrown)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.mugshotSage.opacity(0.36))
            .clipShape(Capsule())
        }
        .padding(12)
        .cardStyle()
    }
}

// MARK: - Place search

/// The map and composer share the field and tap targets. Each screen keeps
/// its own keyboard selection, region, cancellation and submit behavior.
struct PlaceSearchBar<Field: View>: View {
    let focus: FocusState<Bool>.Binding
    let hasQuery: Bool
    let clearLabel: String
    let onClear: () -> Void
    var floatsOverMap = false
    @ViewBuilder let field: (Text) -> Field
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: floatsOverMap ? DesignSystem.Radius.pill : DesignSystem.Radius.control,
            style: .continuous
        )
        HStack(spacing: DesignSystem.Space.sm) {
            HStack(spacing: DesignSystem.Space.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(floatsOverMap ? Color.mugshotSageText : .roastBrown)
                    .accessibilityHidden(true)
                field(Text(textSize.isAccessibilitySize ? "Search" : "Search places").foregroundColor(.roastBrown))
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundColor(.inputText)
                    .tint(.mugshotSageText)
                    .focused(focus)
                    .submitLabel(.search)
            }
            .padding(.leading, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = true }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("placeSearch.inputArea")

            if hasQuery {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.roastBrown)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.trailing, hasQuery ? 4 : 14)
        .background(Color.foamWhite, in: shape)
        .overlay {
            shape.stroke(floatsOverMap && focus.wrappedValue ? Color.mugshotSageText : .mugshotLine)
                .allowsHitTesting(false)
        }
    }
}

struct SearchResultsList: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentObject private var authModel: AppAuthModel
    @Binding var searchText: String
    @ObservedObject var searchService: MapSearchService
    @ObservedObject var dataManager: DataManager
    @Binding var region: MKCoordinateRegion
    @Binding var selectedCafe: Cafe?
    @Binding var showCafeDetail: Bool
    @Binding var isSearchActive: Bool
    var isSearchFieldFocused: FocusState<Bool>.Binding
    var showsNearbyCafeSuggestions = false
    var onSelectCafe: ((Cafe) -> Void)? = nil
    @State private var resolvingRecentID: MapSearchRecent.ID?
    @State private var selectionResolutionTask: Task<Void, Never>?
    
    private var visibleSearchError: String? {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-map-search-error") {
            return "Check your connection and try again."
        }
#endif
        return searchService.searchError
    }

    var body: some View {
        ZStack {
            Color.creamWhite

            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                discoveryLanding
            } else if let error = visibleSearchError {
                ScrollView { searchErrorState(error) }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                activeSearchResults
            }
        }
        .clipShape(RoundedCorner(radius: DesignSystem.Radius.sheet, corners: [.bottomLeft, .bottomRight]))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.mugshotLine)
                .frame(height: 1)
        }
        .onDisappear {
            selectionResolutionTask?.cancel()
            selectionResolutionTask = nil
            resolvingRecentID = nil
            searchService.cancelSearch()
        }
    }

    private var discoveryLanding: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !searchService.recents.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            SearchSectionTitle(title: "Recent", subtitle: nil)
                            Spacer()
                            Button {
                                searchService.removeAllRecents()
                            } label: {
                                Text("Clear")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.mugshotSageText)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear recent searches")
                        }

                        ForEach(searchService.recents) { recent in
                            Button {
                                selectRecent(recent)
                            } label: {
                                SearchLandingRow(
                                    icon: "clock.arrow.circlepath",
                                    title: recent.title,
                                    subtitle: recent.subtitle,
                                    isLoading: resolvingRecentID == recent.id
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(resolvingRecentID != nil)
                            .accessibilityIdentifier(
                                onSelectCafe == nil
                                    ? "map.search.recent.\(recent.id)"
                                    : "logASipV3.cafeSearch.recent.\(recent.id)"
                            )
                        }
                    }
                }

                if onSelectCafe != nil {
                    if showsNearbyCafeSuggestions {
                        closestCafeSection
                    }
                } else {
                    exploreNearbySection
                }

                let mapCenter = CLLocation(
                    latitude: region.center.latitude,
                    longitude: region.center.longitude
                )
                let savedPlaces = Array(dataManager.appData.cafes
                    .filter { cafe in
                        guard cafe.isFavorite || cafe.wantToTry || cafe.visitCount > 0 else {
                            return false
                        }

                        // A composer can select any saved journal cafe, including
                        // manually created places that do not have coordinates yet.
                        guard onSelectCafe == nil else { return true }
                        guard let location = cafe.location else { return false }
                        return CLLocation(
                            latitude: location.latitude,
                            longitude: location.longitude
                        ).distance(from: mapCenter) < 100_000
                    }
                    .prefix(4))
                if !savedPlaces.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SearchSectionTitle(title: "Your places", subtitle: "From your Mugshot journal")
                        ForEach(savedPlaces) { cafe in
                            LocalCafeRow(
                                cafe: cafe,
                                accessibilityIdentifier: onSelectCafe == nil
                                    ? "map.search.local.\(cafe.id.uuidString)"
                                    : "logASipV3.cafeSearch.local.\(cafe.id.uuidString)",
                                onTap: { selectLocalCafe(cafe) }
                            )
                        }
                    }
                } else if onSelectCafe != nil, !showsNearbyCafeSuggestions, searchService.recents.isEmpty {
                    SearchSectionTitle(
                        title: "Find a cafe",
                        subtitle: "Search by name or neighborhood. If nothing matches, you can use the name you typed."
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 22)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var closestCafeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchSectionTitle(title: "Closest cafes", subtitle: nil)

            if searchService.isLoadingNearbyCafes && searchService.nearbyCafeResults.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Finding cafes near you…")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.roastBrown)
                }
                .padding(.vertical, 12)
                .accessibilityLabel("Finding nearby cafes")
            } else if let error = searchService.nearbyCafeError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                    Button("Try nearby again") {
                        searchService.loadNearbyCafes(region: region, force: true)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.vertical, 8)
            } else if searchService.nearbyCafeResults.isEmpty {
                Text("No cafes appeared nearby. Search by name or neighborhood.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(searchService.nearbyCafeResults, id: \.self) { mapItem in
                        SearchResultRow(mapItem: mapItem, region: region) {
                            handleSearchResult(mapItem)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var exploreNearbySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SearchSectionTitle(
                title: "Explore nearby",
                subtitle: "Coffee-first suggestions for this map area"
            )

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible()), count: textSize >= .xxLarge ? 1 : 2),
                spacing: 10
            ) {
                discoveryButton("Coffee", icon: "cup.and.saucer.fill", query: "coffee")
                discoveryButton("Roasters", icon: "flame.fill", query: "coffee roaster")
                discoveryButton("Bakeries", icon: "birthday.cake.fill", query: "bakery")
                discoveryButton("Brunch", icon: "fork.knife", query: "brunch")
            }
        }
    }

    private var activeSearchResults: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let corrected = searchService.correctedQuery {
                    Label("Searching for “\(corrected)”", systemImage: "wand.and.stars")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .accessibilityLabel("Typo corrected. Searching for \(corrected)")
                }

                if !searchService.completions.isEmpty && searchService.searchResults.isEmpty {
                    SearchSectionTitle(title: "Suggestions", subtitle: nil)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    ForEach(searchService.completions.prefix(4), id: \.self) { completion in
                        SearchCompletionRow(completion: completion) {
                            selectCompletion(completion)
                        }
                    }
                }

                if searchService.isUpdatingSuggestions {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Updating suggestions…")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .accessibilityLabel("Updating suggestions")
                }

                if searchService.isSearching {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(searchService.searchResults.isEmpty ? "Finding the best matches…" : "Updating results…")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .accessibilityLabel("Searching")
                }

                if !searchService.searchResults.isEmpty {
                    HStack {
                        SearchSectionTitle(
                            title: "Places",
                            subtitle: searchService.searchedExpandedArea ? "Including a wider area" : "Best matches first"
                        )
                        Spacer()
                        Text("\(searchService.searchResults.count)")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.roastBrown)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.sandBeige, in: Capsule())
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                    ForEach(searchService.searchResults, id: \.self) { mapItem in
                        SearchResultRow(mapItem: mapItem, region: region) {
                            handleSearchResult(mapItem)
                        }
                    }
                } else if !searchService.isSearching &&
                    !searchService.isUpdatingSuggestions &&
                    searchService.completions.isEmpty {
                    zeroResultsState
                }
            }
            .padding(.bottom, 18)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var zeroResultsState: some View {
        VStack(spacing: 12) {
            Image(systemName: "map.circle")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.mugshotSageText)
            Text("No places matched “\(searchText)”")
                .font(.headline)
                .foregroundColor(.espressoBrown)
                .multilineTextAlignment(.center)
            Text("Try a place name, street address, neighborhood, or category.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .multilineTextAlignment(.center)
            typedCafeButton
            Button("Browse coffee nearby") {
                runDiscoverySearch("coffee")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(28)
    }

    private func searchErrorState(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("We couldn’t finish that search")
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            Text(error)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
            Button("Try again") { searchService.retry() }
                .buttonStyle(PrimaryButtonStyle())
            typedCafeButton
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func discoveryButton(_ title: String, icon: String, query: String) -> some View {
        Button { runDiscoverySearch(query) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 30, height: 30)
                    .background(Color.mugshotMint.opacity(0.22), in: Circle())
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.espressoBrown)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.mugshotLine, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Explore nearby \(title)")
    }

    private func runDiscoverySearch(_ query: String) {
        searchText = query
        isSearchFieldFocused.wrappedValue = true
        searchService.search(query: query, region: region, immediately: true)
    }

    private func selectRecent(_ recent: MapSearchRecent) {
        guard resolvingRecentID == nil else { return }
        isSearchFieldFocused.wrappedValue = false

        if let cafe = matchingLocalCafe(for: recent) {
            completeSelection(of: cafe, centeredAt: cafe.location)
            return
        }

        resolvingRecentID = recent.id
        selectionResolutionTask?.cancel()
        selectionResolutionTask = Task { @MainActor in
            let mapItem = await searchService.resolve(recent: recent, region: region)
            guard !Task.isCancelled, resolvingRecentID == recent.id else { return }
            resolvingRecentID = nil
            if let mapItem {
                handleSearchResult(mapItem)
            }
        }
    }

    private func selectCompletion(_ completion: MKLocalSearchCompletion) {
        resolvingRecentID = nil
        // Keep the keyboard stable until selection completes. Its dismissal
        // changes the viewport and must not replace this explicit lookup.
        selectionResolutionTask?.cancel()
        selectionResolutionTask = Task { @MainActor in
            guard let mapItem = await searchService.resolve(
                completion: completion,
                region: region
            ), !Task.isCancelled else {
                return
            }
            handleSearchResult(mapItem)
        }
    }

    private func matchingLocalCafe(for recent: MapSearchRecent) -> Cafe? {
        let recentName = normalizedPlaceName(recent.title)
        let nameMatches = dataManager.appData.cafes.filter {
            normalizedPlaceName($0.consumerDisplayName) == recentName
        }
        guard !nameMatches.isEmpty else { return nil }

        let recentAddressTokens = Set(normalizedPlaceText(recent.subtitle).split(separator: " "))
        guard !recentAddressTokens.isEmpty else {
            return nameMatches.count == 1 ? nameMatches[0] : nil
        }

        let rankedMatches = nameMatches
            .map { cafe in
                let cafeAddressTokens = Set(normalizedPlaceText(cafe.address).split(separator: " "))
                return (cafe, cafeAddressTokens.intersection(recentAddressTokens).count)
            }
            .sorted { $0.1 > $1.1 }
        guard let best = rankedMatches.first, best.1 > 0 else { return nil }
        if rankedMatches.count > 1, rankedMatches[1].1 == best.1 { return nil }
        return best.0
    }

    private func normalizedPlaceName(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private func normalizedPlaceText(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    private func selectLocalCafe(_ cafe: Cafe) {
        completeSelection(of: cafe, centeredAt: cafe.location)
    }
    
    private func handleSearchResult(_ mapItem: MKMapItem) {
        guard let location = mapItem.placemark.location?.coordinate else { return }
        
        // Find or create cafe
        let cafe = dataManager.findOrCreateCafe(from: mapItem)
        searchService.recordRecent(mapItem)
        completeSelection(of: cafe, centeredAt: location)
    }

    private func completeSelection(
        of cafe: Cafe,
        centeredAt location: CLLocationCoordinate2D?
    ) {
        selectedCafe = cafe
        if let location {
            withAnimation {
                region = MKCoordinateRegion(
                    center: location,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                )
            }
        }

        // Clear the discovery surface before presenting the destination. The
        // map then remains the sole background behind its cafe card, while the
        // composer dismisses its picker with the same selected value.
        selectionResolutionTask?.cancel()
        selectionResolutionTask = nil
        resolvingRecentID = nil
        isSearchFieldFocused.wrappedValue = false
        searchText = ""
        searchService.cancelSearch()
        isSearchActive = false
        showCafeDetail = onSelectCafe == nil

        Task { await hydrateSelectedCafe(cafe) }
        onSelectCafe?(cafe)
    }

    @MainActor
    private func hydrateSelectedCafe(_ cafe: Cafe) async {
        guard authModel.authenticatedUser != nil else { return }
        do {
            let client = try SupabaseClientProvider.shared.client()
            guard let summary = try await CafeService(client: client).resolveSummary(for: cafe) else {
                return
            }
            let hydrated = dataManager.applyResolvedCafeSummary(summary, toLocalCafeID: cafe.id)
            if selectedCafe?.id == cafe.id {
                selectedCafe = hydrated
            }
        } catch is CancellationError {
            return
        } catch {
            // MapKit results remain usable when community hydration is unavailable.
        }
    }

    private var typedCafeButton: some View {
        Button {
            let name = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let cafe = dataManager.findOrCreateCafe(named: name)
            completeSelection(of: cafe, centeredAt: cafe.location)
        } label: {
            Text("Use \"\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))\" as a cafe")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 44, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SearchSectionTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundColor(.roastBrown)
            }
        }
    }
}

private struct SearchLandingRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let icon: String
    let title: String
    let subtitle: String
    let isLoading: Bool

    init(icon: String, title: String, subtitle: String, isLoading: Bool = false) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.isLoading = isLoading
    }

    var body: some View {
        HStack(spacing: 12) {
            if !textSize.isAccessibilitySize {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.mugshotSageText)
                    .accessibilityHidden(true)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotMint.opacity(0.18), in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundColor(.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundColor(.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Opening cafe")
            } else {
                Image(systemName: "chevron.right")
                    .accessibilityHidden(true)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.roastBrown)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

private struct SearchCompletionRow: View {
    let completion: MKLocalSearchCompletion
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            SearchLandingRow(
                icon: completion.subtitle.isEmpty ? "magnifyingglass" : "mappin.and.ellipse",
                title: completion.title,
                subtitle: completion.subtitle
            )
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([completion.title, completion.subtitle].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

// MARK: - Search Result Row

struct SearchResultRow: View {
    let mapItem: MKMapItem
    let region: MKCoordinateRegion
    let onTap: () -> Void
    
    var distance: String {
        guard let itemLocation = mapItem.placemark.location else { return "" }
        let regionCenter = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
        let distanceInMeters = itemLocation.distance(from: regionCenter)
        
        if distanceInMeters < 1000 {
            return String(format: "%.0f m", distanceInMeters)
        } else {
            return String(format: "%.1f km", distanceInMeters / 1000)
        }
    }
    
    var subtitle: String {
        MapSearchService.subtitle(for: mapItem)
    }

    private var categoryLabel: String? {
        MugshotCafeCategory.display(mapItem.pointOfInterestCategory?.rawValue)
    }

    private var iconName: String {
        switch mapItem.pointOfInterestCategory {
        case .cafe:
            return "cup.and.saucer.fill"
        case .bakery:
            return "birthday.cake.fill"
        case .restaurant:
            return "fork.knife"
        default:
            return "mappin"
        }
    }
    
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: onTap) {
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Image(systemName: iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 36, height: 36)
                    .background(Color.mugshotMint.opacity(0.18), in: Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(mapItem.name ?? "Cafe")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.espressoBrown)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let categoryLabel {
                        Text(categoryLabel)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.mugshotSageText)
                    }
                }
                
                .frame(maxWidth: .infinity, alignment: .leading)
                
                if !distance.isEmpty {
                    Text(distance)
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.tertiaryText)
                }
                
                if textSize < .xxLarge {
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color.foamWhite)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([
            mapItem.name ?? "Place",
            categoryLabel,
            subtitle,
            distance,
            "Show details"
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        Divider()
            .padding(.leading, 64)
    }
}

// MARK: - Local Cafe Row

struct LocalCafeRow: View {
    let cafe: Cafe
    let accessibilityIdentifier: String
    let onTap: () -> Void
    
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: onTap) {
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(cafe.consumerDisplayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.espressoBrown)
                    
                    if !cafe.address.isEmpty {
                        Text(cafe.address)
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                    }
                }
                
                .frame(maxWidth: .infinity, alignment: .leading)
                
                HStack(spacing: 4) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(Color.mugshotSageText)
                        .font(.footnote)
                    Text(cafe.consumerScoreLabel)
                        .font(.subheadline)
                        .foregroundColor(.roastBrown)
                }
                
                if textSize < .xxLarge {
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(Color.foamWhite)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityIdentifier)
        Divider()
            .padding(.leading)
    }
}
