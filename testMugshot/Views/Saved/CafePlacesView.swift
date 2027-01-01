import GooglePlacesSwift
import SwiftUI

@MainActor
enum CafePlaces {
    // Resolve lazily on the first eligible detail. The client is process-wide.
    static let enabled: Bool = {
        guard !MugshotLaunchEnvironment.isUITesting,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              let key = Bundle.main.object(forInfoDictionaryKey: "MUGSHOT_PLACES_UI_KEY") as? String,
              key.hasPrefix("AIza"), key.utf8.count == 39 else { return false }
        return PlacesClient.provideAPIKey(key)
    }()

    static let configuration = PlaceDetailsConfiguration(
        content: [.media(), .rating(), .type(), .price(), .accessibleEntranceIcon(), .openNowStatus(), .reviews()],
        preferTruncation: false,
        theme: theme
    )

    // Let people compare the provisional listing with the native header.
    static let matchConfiguration: PlaceDetailsConfiguration = {
        var style = theme
        style.font.displaySmall = .system(size: 18, weight: .semibold)
        return PlaceDetailsConfiguration(content: configuration.content.union([.name()]),
                                         preferTruncation: false, theme: style)
    }()

    // Adding openingHours moves reviews behind an Overview tab in SDK 11.4.1.
    // Keep attribution, authors, image credits and Maps actions in the SDK.
    static var theme: PlacesMaterialTheme {
        var theme = PlacesMaterialTheme()
        theme.color.surface = .creamWhite
        theme.color.outlineDecorative = .creamWhite
        theme.color.onSurface = .espressoBrown
        theme.color.onSurfaceVariant = .roastBrown
        theme.color.primary = .mugshotSageText
        theme.color.positive = .mugshotSageText
        theme.color.negative = .roastBrown
        theme.color.info = .mugshotSageText
        theme.color.secondaryContainer = .sandBeige
        theme.color.onSecondaryContainer = .roastBrown
        theme.color.neutralContainer = .sandBeige
        theme.color.onNeutralContainer = .roastBrown
        theme.color.starRating = .mugshotSageText
        theme.color.disabledSurface = .mugshotLine
        theme.color.buttonBorder = .clear
        theme.shape.cornerRadius = 0
        theme.shape.cornerRadiusCollageOuter = 20
        theme.shape.cornerRadiusThumbnail = 8
        theme.shape.cornerRadiusButton = 20
        theme.measurement.borderWidth = 0
        theme.measurement.borderWidthButton = 0
        theme.measurement.spacingExtraSmall = 4
        theme.measurement.spacingSmall = 7
        theme.measurement.spacingMedium = 12
        theme.measurement.spacingLarge = 16
        theme.measurement.spacingExtraLarge = 20
        theme.measurement.spacingTwoExtraLarge = 24
        theme.font.displaySmall = .system(size: 30, design: .serif)
        theme.font.headlineMedium = .system(size: 24, design: .serif)
        theme.font.bodyMedium = .system(size: 16)
        theme.font.bodySmall = .system(size: 15)
        theme.font.labelMedium = .system(size: 12, weight: .medium)
        theme.font.labelLarge = .system(size: 14, weight: .semibold)
        theme.attribution.lightModeColor = .gray
        return theme
    }
}

struct CafePlacesNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Google Maps").font(.headline)
            if CafeTextSearch.isConfigured {
                Text("Mugshot can send a public business name and address to Google to find a likely match. Google receives the place ID for photos, opening status and reviews, plus searches you submit. Your notes, location and journal stay out of those requests.")
                Text("When signed in, Mugshot checks for a shared match using your account and location IDs. This device remembers local choices and hides flagged listings for you. Only reports or suggestions you submit go to shared review.")
            } else {
                Text("Mugshot sends a matched place ID to Google for photos, opening status and reviews. If you search, Google receives what you type. Your private notes, friends and journal stay out of those requests.")
                Text("Choosing a result only changes this screen. If you send a suggestion or flag a wrong location, Mugshot receives your account and the location IDs for review.")
            }
            Link("Google Maps terms", destination: URL(string: "https://www.google.com/help/terms_maps/")!)
            Link("Google privacy policy", destination: URL(string: "https://policies.google.com/privacy")!)
            NavigationLink("Google Places open source licenses") {
                ScrollView {
                    Text(PlacesClient.openSourceLicenseInfo).font(.footnote).textSelection(.enabled).padding()
                }
                .navigationTitle("Licenses")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.roastBrown)
        .tint(.mugshotSageText)
    }
}

enum CafePlacePhase: Equatable {
    case loading, verified(String), unmatched, failed

    static func resolved(expected: String?, returned: String?) -> Self {
        guard let expected, expected == returned else { return .unmatched }
        return .verified(expected)
    }

    var verifiedID: String? {
        if case let .verified(id) = self { return id }
        return nil
    }

    var needsCard: Bool { self == .loading || verifiedID != nil }
}

struct CafePlaceLayout: Equatable {
    var contentHeight: CGFloat = 0
    var offset = 0
    var expanded = false

    func offersExpansion(preview: CGFloat) -> Bool {
        // Avoid removing a button taller than the newly revealed content.
        !expanded && contentHeight > preview + 96
    }

    func height(preview: CGFloat) -> CGFloat {
        if contentHeight <= 0 { return preview }
        return offersExpansion(preview: preview) ? preview : max(120, contentHeight)
    }

    mutating func expand(preview: CGFloat, pageOffset: CGFloat) -> CGFloat? {
        guard offersExpansion(preview: preview) else { return nil }
        expanded = true
        return max(0, pageOffset) + CGFloat(max(0, offset))
    }
}

/// The host only sizes the official view. It never copies Google's review
/// strings, selects individual photos or creates a second view to expand.
private struct CafePlacesView<Fallback: View, Controls: View>: View {
    let target: CafePlaceTarget
    let googleID: String?
    let showMatch: Bool
    @Binding var pageOffset: CGFloat
    @Binding var restorePosition: CGFloat?
    @ViewBuilder let fallback: () -> Fallback
    @ViewBuilder let controls: (CafePlacePhase) -> Controls
    @State private var phase = CafePlacePhase.loading
    @State private var attempt = 0
    @State private var layout = CafePlaceLayout()
    @ScaledMetric(relativeTo: .body) private var preview: CGFloat = 710

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showMatch, phase.verifiedID != nil { controls(phase) }
            if let googleID, CafePlaces.enabled, phase.needsCard {
                card(googleID: googleID)
            } else {
                fallback()
                if phase == .failed {
                    Button {
                        attempt += 1
                        layout = CafePlaceLayout()
                        phase = .loading
                    } label: {
                        Label("Retry Google details", systemImage: "arrow.clockwise")
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 18)
                }
            }
            if !showMatch || phase.verifiedID == nil { controls(phase) }
            if let url = target.listingURL(verifiedID: phase == .unmatched ? nil : googleID) {
                Link(destination: url) {
                    HStack {
                        Label("Hours and reviews", systemImage: "clock")
                        Spacer()
                        Text("Google Maps")
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .padding(.horizontal, 18)
                .accessibilityHint("Opens Google Maps for this cafe")
                .accessibilityIdentifier("cafe.detail.hours")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.mugshotSageText)
    }

    @ViewBuilder
    private func card(googleID: String) -> some View {
        let request = attempt
        let ready = phase.verifiedID != nil
        CafePlaceCard(googleID: googleID, showMatch: showMatch) { result in
            guard request == attempt, phase == .loading else { return }
            phase = result
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--debug-open-live-cafe") {
                FileHandle.standardError.write(Data("Live cafe detail verified: \(result.verifiedID != nil)\n".utf8))
            }
            #endif
        }
        .id(request)
        .onScrollGeometryChange(for: [Int].self) { geometry in
            [Int(ceil(geometry.contentSize.height + geometry.contentInsets.top
                 + geometry.contentInsets.bottom)), Int(geometry.contentOffset.y)]
        } action: { _, values in
            layout.contentHeight = CGFloat(values[0])
            layout.offset = values[1]
        }
        .frame(height: ready ? layout.height(preview: preview) : preview)
        .opacity(ready ? 1 : 0)
        .frame(height: ready ? nil : 80)
        .clipped()
        .allowsHitTesting(ready)
        .accessibilityHidden(!ready)
        .overlay {
            if !ready { ProgressView("Looking up cafe details…").font(.subheadline) }
        }
        .task(id: request) {
            do { try await Task.sleep(for: .seconds(14)) } catch { return }
            if phase == .loading, request == attempt { phase = .failed }
        }
        if ready && layout.offersExpansion(preview: preview) {
            Button {
                restorePosition = layout.expand(preview: preview, pageOffset: pageOffset)
            } label: {
                Label("Keep reading", systemImage: "chevron.down")
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.mugshotMint.opacity(0.34), in: Capsule())
            }
            .accessibilityHint("Expands Google reviews on this page")
            .padding(.horizontal, 18)
        }
    }
}

private struct CafePlaceCard: View {
    let googleID: String
    let showMatch: Bool
    let complete: (CafePlacePhase) -> Void
    @State private var query: PlaceDetailsQuery

    init(googleID: String, showMatch: Bool, complete: @escaping (CafePlacePhase) -> Void) {
        self.googleID = googleID
        self.showMatch = showMatch
        self.complete = complete
        _query = State(initialValue: PlaceDetailsQuery(identifier: .placeID(googleID)))
    }

    var body: some View {
        PlaceDetailsView(query: $query, configuration: showMatch ? CafePlaces.matchConfiguration : CafePlaces.configuration) { result in
            if result.error != nil {
                complete(.failed)
            } else if let place = result.place {
                complete(.resolved(expected: googleID, returned: place.placeID))
            }
        }
    }
}

/// A new account or catalog identity discards all transient choices. Bookmark
/// and note changes must not instantiate another Google component.
struct CafePlaceScope: Hashable {
    let target: CafePlaceTarget?
    let key: CafePlaceKey?
    let viewer: UUID?
    let localID: UUID
    let appleID: String?

    init(cafe: Cafe, target: CafePlaceTarget?, viewer: UUID?) {
        let current = CafePlaceTarget(cafe: cafe)
        if let current, let target, target == current || target.sameListing(as: current) {
            self.target = target
        } else {
            self.target = current
        }
        self.viewer = viewer
        localID = cafe.id
        appleID = cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty
        key = CafePlaceKey(cafe: cafe, viewer: viewer)
    }
}

struct CafePlacePanel<Fallback: View>: View {
    let cafe: Cafe
    let scope: CafePlaceScope
    @Binding var pageOffset: CGFloat
    @Binding var restorePosition: CGFloat?
    @ViewBuilder let fallback: () -> Fallback

    @State private var link: CafePlaceLink?
    @State private var canSubmit = false
    @State private var lookupAttempt = 0
    @State private var choosing = false
    @State private var confirmation: CafePlaceSubmission?
    @State private var sending: CafePlaceSubmission?
    @State private var failed: CafePlaceSubmission?
    @State private var sent: CafePlaceSubmission?
    @State private var locallyHidden = false
    @State private var rememberChoice = false
    @State private var lastHidden: CafePlaceLink?
    @State private var restoreHidden: (() -> Bool)?

    private func undoHide() {
        guard let lastHidden, let restoreHidden else { return }
        choosing = false
        if restoreHidden() {
            locallyHidden = false
            link = lastHidden
        } else {
            link = nil
            lookupAttempt += 1
        }
        self.restoreHidden = nil
        self.lastHidden = nil
    }

    private var memory: CafePlaceMemory? {
        guard CafeTextSearch.isConfigured else { return nil }
        return CafePlaceMemory(cafe: cafe, viewer: scope.viewer)
    }

    // A catalog row can acquire a provider ID for display without changing
    // the saved cafe, its visits or the native directions target.
    private var target: CafePlaceTarget? {
        if let target = scope.target { return target }
        guard let id = link?.googleID else { return nil }
        var displayed = cafe
        displayed.googlePlaceID = id
        return CafePlaceTarget(cafe: displayed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let target {
                CafePlacesView(target: target, googleID: link?.googleID,
                               showMatch: memory != nil && !canSubmit, pageOffset: $pageOffset,
                               restorePosition: $restorePosition, fallback: fallback) { phase in
                    controls(phase)
                }
                .id(link?.googleID)
            } else {
                fallback()
                if memory != nil, scope.key != nil, link?.googleID == nil {
                    controls(.unmatched)
                }
            }
            feedback
        }
        .task(id: lookupAttempt) { await lookup() }
        .task(id: sending) {
            if let sending { await submit(sending) }
        }
        .sheet(isPresented: $choosing) {
            CafePlacePicker(hidden: locallyHidden, onUndo: restoreHidden == nil ? nil : undoHide,
                            isHidden: { memory?.isHidden($0) == true }) { id in
                guard let id = CafePlaceTarget.placeID(id) else { return }
                guard memory?.isHidden(id) != true else { return }
                choosing = false
                locallyHidden = false
                restoreHidden = nil
                lastHidden = nil
                rememberChoice = memory != nil && !canSubmit
                link = .selection(id)
                restorePosition = nil
                sent = nil
                failed = nil
            }
        }
        .confirmationDialog(
            confirmation?.isReport == true ? "Wrong Google location?" : "Suggest this location?",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible,
            presenting: confirmation
        ) { change in
            Button(change.isReport ? "Hide and report" : "Send for review") {
                guard canSubmit, change == link?.submission, sending == nil else { return }
                if change.isReport {
                    memory?.hide(change.googleID)
                    link = .missing
                    restorePosition = nil
                }
                sending = change
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(change.isReport
                 ? "Mugshot will hide this listing for you and send the location IDs for review."
                 : "Send the location IDs to Mugshot for review. This won’t change the listing for anyone else.")
        }
    }

    @ViewBuilder
    private func controls(_ phase: CafePlacePhase) -> some View {
        if CafePlaces.enabled, let link, sending == nil, failed == nil {
            VStack(alignment: .leading, spacing: 4) {
                if let id = phase.verifiedID, id == link.googleID, !canSubmit, let memory {
                    HStack(spacing: 12) {
                        if case .automatic = link {
                            Text("Likely match")
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        } else if link.isSelection {
                            Text("Your pick")
                                .font(.footnote)
                                .foregroundStyle(Color.roastBrown)
                        }
                        Spacer(minLength: 0)
                        Button {
                            lastHidden = link
                            restoreHidden = memory.hide(id)
                            locallyHidden = true
                            self.link = .missing
                            restorePosition = nil
                            choosing = true
                        } label: {
                            Label("Wrong location?", systemImage: "flag")
                                .frame(minHeight: 44)
                        }
                        .accessibilityHint("Hides this listing on this device and opens the location picker.")
                        .accessibilityIdentifier("cafe.detail.place.wrong")
                    }
                    .onAppear {
                        if case .automatic = link { memory.remember(link) }
                        if rememberChoice, link.isSelection {
                            memory.remember(link)
                            rememberChoice = false
                        }
                    }
                } else if link.isSelection && (canSubmit || memory == nil) {
                    Text("Your selection is only shown on this screen.")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
                if locallyHidden {
                    Text("Location hidden on this device.")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
                if phase.verifiedID != nil, canSubmit, let action = link.submission, scope.key != nil, sent != action {
                    Button {
                        confirmation = action
                    } label: {
                        Label(action.isReport ? "Wrong location?" : "Suggest this match",
                              systemImage: action.isReport ? "flag" : "checkmark.circle")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("cafe.detail.place.review")
                }
                if link.googleID == nil || phase == .unmatched || phase == .failed || (link.canChooseAgain && memory == nil) || (link.isSelection && canSubmit) {
                    Button { choosing = true } label: {
                        Label(locallyHidden ? "Choose the right location" : (link.canChooseAgain ? "Choose another location" : "Find on Google"),
                              systemImage: "magnifyingglass")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("cafe.detail.place.choose")
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 4) {
            if sending != nil {
                ProgressView("Sending…")
            } else if let failed {
                Text("We couldn’t confirm your submission.")
                HStack {
                    Button("Try again") {
                        self.failed = nil
                        sending = failed
                    }
                    Spacer()
                    Button("Dismiss") { self.failed = nil }
                }
                .frame(minHeight: 44)
            } else if let sent {
                Text(sent.isReport ? "Listing hidden for you. Report sent." : "Suggestion sent for review.")
            } else if link == .unavailable, scope.target != nil {
                Button {
                    link = nil
                    lookupAttempt += 1
                } label: {
                    Label("Retry location match", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.roastBrown)
        .padding(.horizontal, 18)
    }

    private func lookup() async {
        guard link == nil, scope.target != nil || scope.key != nil,
              CafePlaces.enabled else { return }
        let pilot = CafePlacePilot.verifiedID(for: cafe).flatMap(CafePlaceTarget.placeID).map(CafePlaceLink.pilot)
        guard let key = scope.key else {
            await localLookup(pilot: pilot)
            return
        }
        do {
            let result = try await CafePlaceLinkService.connected().lookup(key)
            guard !Task.isCancelled, link == nil else { return }
            canSubmit = true
            if let id = result.googleID, memory?.isHidden(id) == true {
                locallyHidden = true
                link = .missing
            } else {
                link = result
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, link == nil else { return }
            // A missing endpoint is the only rollout gap where a local
            // snapshot may stand in. Never override an auth or network error.
            if CafePlaceLinkService.isUndeployed(error) {
                await localLookup(pilot: pilot)
            } else {
                link = .unavailable
            }
        }
    }

    private func localLookup(pilot: CafePlaceLink?) async {
        guard !Task.isCancelled, link == nil else { return }
        if let saved = memory?.reusable {
            locallyHidden = saved == .missing
            link = saved
            return
        }
        if let pilot {
            link = pilot
            return
        }
        guard let memory, let query = CafeLookupDirectory.current.query(for: cafe) else {
            link = .missing
            return
        }
        do {
            let id = try await CafeTextSearch.shared.match(query)
            guard !Task.isCancelled, link == nil else { return }
            // A flag or a manual correction from another sheet wins a race.
            if let saved = memory.reusable {
                locallyHidden = saved == .missing
                link = saved
            } else if let id, !memory.isHidden(id) {
                link = .automatic(id)
            } else {
                link = .missing
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--debug-open-live-cafe") {
                FileHandle.standardError.write(Data("Cafe Text Search single result: \(id != nil)\n".utf8))
            }
            #endif
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, link == nil else { return }
            link = .unavailable
        }
    }

    private func submit(_ change: CafePlaceSubmission) async {
        guard let key = scope.key else { return }
        do {
            let ok = try await CafePlaceLinkService.connected().submit(change, for: key)
            guard sending == change else { return }
            if ok { sent = change } else { failed = change }
        } catch {
            guard sending == change else { return }
            failed = change
        }
        sending = nil
    }
}

private extension CafePlaceSubmission {
    var isReport: Bool {
        if case .report = self { return true }
        return false
    }
}

private extension CafePlaceLink {
    var canChooseAgain: Bool {
        if case .pilot = self { return true }
        return isSelection
    }

    var isSelection: Bool {
        if case .selection = self { return true }
        return false
    }
}
