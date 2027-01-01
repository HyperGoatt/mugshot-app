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

    // Adding openingHours moves reviews behind an Overview tab in SDK 11.4.1.
    // Keep attribution, authors, image credits and Maps actions in the SDK.
    private static var theme: PlacesMaterialTheme {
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
            Text("For supported cafes, Mugshot sends the cafe’s place ID to Google for photos, opening status and reviews. Your notes, friends and journal entries stay out of the request.")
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
struct CafePlacesView<Fallback: View>: View {
    let target: CafePlaceTarget
    @Binding var pageOffset: CGFloat
    @Binding var restorePosition: CGFloat?
    @ViewBuilder let fallback: () -> Fallback
    @State private var phase = CafePlacePhase.loading
    @State private var attempt = 0
    @State private var layout = CafePlaceLayout()
    @ScaledMetric(relativeTo: .body) private var preview: CGFloat = 710

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let googleID = target.googleID, CafePlaces.enabled, phase.needsCard {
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
            if let url = target.listingURL(verifiedID: phase.verifiedID) {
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
        CafePlaceCard(googleID: googleID) { result in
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
    let complete: (CafePlacePhase) -> Void
    @State private var query: PlaceDetailsQuery

    init(googleID: String, complete: @escaping (CafePlacePhase) -> Void) {
        self.googleID = googleID
        self.complete = complete
        _query = State(initialValue: PlaceDetailsQuery(identifier: .placeID(googleID)))
    }

    var body: some View {
        PlaceDetailsView(query: $query, configuration: CafePlaces.configuration) { result in
            if result.error != nil {
                complete(.failed)
            } else if let place = result.place {
                complete(.resolved(expected: googleID, returned: place.placeID))
            }
        }
    }
}
