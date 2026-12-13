import SwiftUI
import UIKit

enum MugshotPostAspectRatioPolicy {
    static let minimum: CGFloat = 3.0 / 4.0
    static let maximum: CGFloat = 1.91
    static let fallback: CGFloat = minimum

    static func clamped(_ ratio: CGFloat) -> CGFloat {
        guard ratio.isFinite, ratio > 0 else { return fallback }
        return min(max(ratio, minimum), maximum)
    }

    static func ratio(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return fallback }
        return clamped(size.width / size.height)
    }

    static func carouselRatio(for imageSizes: [CGSize]) -> CGFloat {
        guard let first = imageSizes.first else { return fallback }
        return ratio(for: first)
    }
}

enum MugshotPostLocationLine {
    static func locality(
        address: String?,
        cityState: String?,
        city: String?
    ) -> String? {
        locality(from: address)
            ?? locality(from: cityState)
            ?? locality(from: city)
    }

    static func locality(from rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        var components = rawValue
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !components.isEmpty else { return nil }

        if let last = components.last,
           ["united states", "usa", "us"].contains(last.lowercased()) {
            components.removeLast()
        }

        if let stateIndex = components.lastIndex(where: isStateComponent),
           stateIndex > components.startIndex {
            let city = components[components.index(before: stateIndex)]
            let state = normalizedState(components[stateIndex])
            guard !city.isEmpty, let state else { return nil }
            return "\(city), \(state)"
        }

        guard let first = components.first else { return nil }

        // A lone street line is not a locality and is too precise for the
        // compact post/share surface. Prefer no secondary line until a city is
        // available.
        if components.count == 1, first.contains(where: \.isNumber) {
            return nil
        }

        if components.count >= 2,
           first.contains(where: \.isNumber),
           let last = components.last {
            return last
        }
        return first
    }

    static func displayName(name: String, locality: String?) -> String {
        guard let locality = locality?.trimmingCharacters(in: .whitespacesAndNewlines),
              !locality.isEmpty,
              locality.caseInsensitiveCompare(name) != .orderedSame else {
            return name
        }
        return "\(name) | \(locality)"
    }

    private static func isStateComponent(_ value: String) -> Bool {
        normalizedState(value) != nil
    }

    private static func normalizedState(_ value: String) -> String? {
        let candidate = value
            .split(whereSeparator: \.isWhitespace)
            .first
            .map(String.init)?
            .uppercased()
        guard let candidate,
              candidate.count == 2,
              candidate.allSatisfy(\.isLetter) else {
            return nil
        }
        return candidate
    }
}

final class MugshotPostAspectRatioCache: @unchecked Sendable {
    static let shared = MugshotPostAspectRatioCache()
    private let cache = NSCache<NSString, NSNumber>()

    func ratio(for key: String) -> CGFloat? {
        cache.object(forKey: key as NSString).map { CGFloat(truncating: $0) }
    }

    func store(_ ratio: CGFloat, for key: String) {
        cache.setObject(NSNumber(value: Double(ratio)), forKey: key as NSString)
    }
}

private struct MugshotImageSizeReporterKey: EnvironmentKey {
    static let defaultValue: ((CGSize) -> Void)? = nil
}

extension EnvironmentValues {
    var mugshotImageSizeReporter: ((CGSize) -> Void)? {
        get { self[MugshotImageSizeReporterKey.self] }
        set { self[MugshotImageSizeReporterKey.self] = newValue }
    }
}

enum MugshotPostMediaSource: Hashable {
    case local(String)
    case remote(String)
    case asset(String)
    case placeholder(usesMugsyFallback: Bool, stableID: String)

    var cacheKey: String {
        switch self {
        case .local(let path): return "local:\(path)"
        case .remote(let url): return "remote:\(url)"
        case .asset(let name): return "asset:\(name)"
        case .placeholder(let usesMugsyFallback, let stableID):
            return "placeholder:\(usesMugsyFallback):\(stableID)"
        }
    }
}

struct MugshotPostMediaImage: View {
    let source: MugshotPostMediaSource
    @Environment(\.mugshotImageSizeReporter) private var reportImageSize

    var body: some View {
        Group {
            switch source {
            case .local(let path):
                PhotoImageView(photoPath: path)
            case .remote(let url):
                RemotePhotoImageView(urlString: url, placeholderSystemName: "photo.on.rectangle")
            case .asset(let name):
                Image(name)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .onAppear {
                        if let size = UIImage(named: name)?.size {
                            reportImageSize?(size)
                        }
                    }
            case .placeholder(let usesMugsyFallback, let stableID):
                MugsyPhotoPlaceholderView(
                    scene: MugsySceneResolver.scene(
                        for: usesMugsyFallback ? .missedSipPhoto : .sipMemory,
                        stableID: stableID
                    ),
                    style: .card,
                    photoDescription: usesMugsyFallback ? "Oops, missed the photo" : "No sip photo"
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

struct MugshotPostAuthor: View {
    let name: String
    let handle: String
    let avatar: String?
    let timestamp: String
    var badge: String?
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                if !textSize.isAccessibilitySize {
                    MugshotAvatar(name: name, size: 38, imageURL: avatar)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                    Text("\(handle) · \(timestamp)")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                    if let badge, textSize.isAccessibilitySize {
                        badgeLabel(badge)
                    }
                }
                if let badge, !textSize.isAccessibilitySize {
                    Spacer(minLength: 0)
                    badgeLabel(badge).fixedSize()
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badgeLabel(_ badge: String) -> some View {
        Text(badge)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.mugshotSageText)
    }
}

/// The cover controls the crop. Type and controls have their own space, so
/// they remain readable regardless of a photo’s contrast or aspect ratio.
struct MugshotAdaptivePostMedia<Content: View>: View {
    let cover: MugshotPostMediaSource
    let drinkName: String
    let locationName: String
    let locationDetail: String?
    let score: Double
    var onLocationTap: (() -> Void)?
    var locationAccessibilityIdentifier: String?
    var onMediaTap: (() -> Void)?
    @ViewBuilder let content: () -> Content

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var measurement: (key: String, ratio: CGFloat)?

    var body: some View {
        Group {
            if case .placeholder(let missed, _) = cover {
                let layout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                layout {
                    artwork {
                        MugshotPostMediaImage(source: cover)
                            .frame(width: 96, height: 112)
                    }
                    .accessibilityHidden(onMediaTap == nil)
                    VStack(alignment: .leading, spacing: 6) {
                        identity
                        Text(missed ? "Oops, missed the photo" : "No sip photo")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    identity
                    artwork {
                        Rectangle().fill(Color.sandBeige)
                            .aspectRatio(aspectRatio, contentMode: .fit)
                            .overlay {
                                content()
                                    .environment(\.mugshotImageSizeReporter, reportImageSize)
                            }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func artwork<Media: View>(@ViewBuilder _ media: () -> Media) -> some View {
        let surface = media()
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        if let onMediaTap {
            surface
                .onTapGesture(perform: onMediaTap)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Open \(drinkName) at \(displayLocationName)")
                .accessibilityHint("Opens post details")
                .accessibilityAction { onMediaTap() }
        } else {
            surface
        }
    }

    private var identity: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(drinkName)
                    .font(.system(.title2, design: .serif))
                    .tracking(-0.2)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                if let onLocationTap {
                    Button(action: onLocationTap) {
                        HStack(spacing: 5) {
                            location
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.mugshotSageText)
                                .accessibilityHidden(true)
                        }
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(locationAccessibilityIdentifier ?? "sip.detail.cafe")
                    .accessibilityLabel(locationName)
                    .accessibilityValue(visibleLocality ?? "")
                    .accessibilityHint("Opens this cafe")
                } else {
                    location
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if score > 0 {
                    let number = score.formatted(.number.precision(.fractionLength(1)))
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .accessibilityHidden(true)
                        Text(number)
                            .accessibilityValue("out of 5, Mugshot score")
                    }
                } else {
                    Text("Unrated")
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.roastBrown)
            .layoutPriority(1)
        }
    }

    private var location: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(locationName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
            if let visibleLocality {
                Text(visibleLocality)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var visibleLocality: String? {
        guard let detail = locationDetail?.remoteTrimmedNonEmpty,
              detail.caseInsensitiveCompare(locationName) != .orderedSame else { return nil }
        return detail
    }

    private var displayLocationName: String {
        MugshotPostLocationLine.displayName(name: locationName, locality: locationDetail)
    }

    private var aspectRatio: CGFloat {
        if let measurement, measurement.key == cover.cacheKey { return measurement.ratio }
        return MugshotPostAspectRatioCache.shared.ratio(for: cover.cacheKey)
            ?? MugshotPostAspectRatioPolicy.fallback
    }

    private func reportImageSize(_ size: CGSize) {
        let ratio = MugshotPostAspectRatioPolicy.ratio(for: size)
        guard measurement?.key != cover.cacheKey || abs(aspectRatio - ratio) > 0.001 else { return }
        MugshotPostAspectRatioCache.shared.store(ratio, for: cover.cacheKey)
        measurement = (cover.cacheKey, ratio)
    }
}

enum MugshotCaptionTruncation {
    static let suffix = "… more"

    static func truncatedText(
        _ text: String,
        width: CGFloat,
        font: UIFont,
        lineLimit: Int = 2
    ) -> String? {
        guard width > 0, lineLimit > 0 else { return nil }
        let fullHeight = measuredHeight(text, width: width, font: font)
        let allowedHeight = ceil(font.lineHeight * CGFloat(lineLimit))
        guard fullHeight > allowedHeight + 0.5 else { return nil }

        let characters = Array(text)
        var lower = 0
        var upper = characters.count
        var best = ""

        while lower <= upper {
            let midpoint = (lower + upper) / 2
            let prefix = String(characters.prefix(midpoint))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = prefix + suffix
            if measuredHeight(candidate, width: width, font: font) <= allowedHeight + 0.5 {
                best = prefix
                lower = midpoint + 1
            } else {
                upper = midpoint - 1
            }
        }

        return best + suffix
    }

    private static func measuredHeight(_ text: String, width: CGFloat, font: UIFont) -> CGFloat {
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        return ceil(bounds.height)
    }
}

struct MugshotExpandableCaption: View {
    let caption: String
    var mentions: [Mention] = []
    var alwaysExpanded = false
    var usesDetailTypography = false
    @State private var isExpanded = false
    @State private var availableWidth: CGFloat = 0

    private var measurementFont: UIFont {
        usesDetailTypography
            ? UIFont.preferredFont(forTextStyle: .body)
            : UIFont.preferredFont(forTextStyle: .subheadline)
    }

    private var truncatedCaption: String? {
        guard !alwaysExpanded, !isExpanded else { return nil }
        return MugshotCaptionTruncation.truncatedText(
            caption,
            width: availableWidth,
            font: measurementFont
        )
    }

    var body: some View {
        Group {
            if let truncatedCaption {
                Button {
                    isExpanded = true
                } label: {
                    Text(MentionTextFormatter.attributedString(for: truncatedCaption))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(caption)
                .accessibilityHint("Expands the full caption")
                .accessibilityIdentifier("feed.caption.more")
            } else {
                Text(MentionTextFormatter.attributedString(for: caption))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(caption)
            }
        }
        .font(usesDetailTypography ? .body : .subheadline)
        .foregroundStyle(Color.roastBrown)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { availableWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, width in
                        availableWidth = width
                    }
            }
        }
    }
}

struct MugshotFeedPostPresentation {
    let visitID: UUID
    let mediaSources: [MugshotPostMediaSource]
    let drinkName: String
    let locationName: String
    let locationDetail: String?
    let score: Double
    let caption: String?
    let mentions: [Mention]
    let authorName: String
    let username: String
    let avatarURL: String?
    let timestamp: String
    let authorBadge: String?
    let recommendation: String?
    let recommendationSystemImage: String
}

/// Owned by the Feed, rather than a recycled LazyVStack row. This object does
/// not publish changes across the Feed when one carousel advances.
final class FeedMediaSelectionStore {
    private var selections: [UUID: String] = [:]
    func selection(for visitID: UUID, available: [String]) -> String? {
        if let key = selections[visitID], available.contains(key) { return key }
        selections[visitID] = available.first
        return available.first
    }
    func select(_ key: String?, for visitID: UUID) { selections[visitID] = key }
}

private struct FeedMediaSelectionKey: EnvironmentKey {
    static let defaultValue: FeedMediaSelectionStore? = nil
}

extension EnvironmentValues {
    var feedMediaSelections: FeedMediaSelectionStore? {
        get { self[FeedMediaSelectionKey.self] }
        set { self[FeedMediaSelectionKey.self] = newValue }
    }
}

struct MugshotFeedPostCard<Footer: View>: View {
    let presentation: MugshotFeedPostPresentation
    let onOpen: () -> Void
    var onAuthorTap: (() -> Void)? = nil
    var onCafeTap: (() -> Void)? = nil
    var cafeAccessibilityIdentifier: String? = nil
    var onMediaOpen: ((String) -> Void)? = nil
    @State private var selectedMediaKey: String?
    @Environment(\.feedMediaSelections) private var mediaSelections
    @ViewBuilder let footer: () -> Footer

    init(
        presentation: MugshotFeedPostPresentation,
        onOpen: @escaping () -> Void,
        onAuthorTap: (() -> Void)? = nil,
        onCafeTap: (() -> Void)? = nil,
        cafeAccessibilityIdentifier: String? = nil,
        onMediaOpen: ((String) -> Void)? = nil,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.presentation = presentation
        self.onOpen = onOpen
        self.onAuthorTap = onAuthorTap
        self.onCafeTap = onCafeTap
        self.cafeAccessibilityIdentifier = cafeAccessibilityIdentifier
        self.onMediaOpen = onMediaOpen
        let first = presentation.mediaSources.first?.cacheKey
        _selectedMediaKey = State(initialValue: first)
        self.footer = footer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MugshotPostAuthor(
                name: presentation.authorName,
                handle: "@\(presentation.username)",
                avatar: presentation.avatarURL,
                timestamp: presentation.timestamp,
                badge: presentation.authorBadge,
                action: onAuthorTap ?? onOpen
            )
            .accessibilityHint(onAuthorTap == nil ? "Opens this sip" : "Opens this creator’s profile")

            if let recommendation = presentation.recommendation {
                Button(action: onOpen) {
                    Label(recommendation, systemImage: presentation.recommendationSystemImage)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Recommended because \(recommendation)")
            }

            MugshotAdaptivePostMedia(
                cover: presentation.mediaSources.first ?? .placeholder(
                    usesMugsyFallback: false, stableID: presentation.visitID.uuidString
                ),
                drinkName: presentation.drinkName,
                locationName: presentation.locationName,
                locationDetail: presentation.locationDetail,
                score: presentation.score,
                onLocationTap: onCafeTap,
                locationAccessibilityIdentifier: cafeAccessibilityIdentifier,
                onMediaTap: openSelectedMedia
            ) {
                MugshotFeedMediaCarousel(
                    sources: presentation.mediaSources,
                    selectedMediaKey: $selectedMediaKey
                )
            }

            if let caption = presentation.caption {
                MugshotExpandableCaption(caption: caption, mentions: presentation.mentions)
                    .lineSpacing(2)
            }

            footer()
            Divider()
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("feed.visitCard.\(presentation.visitID.uuidString)")
        .onAppear {
            if let mediaSelections {
                selectedMediaKey = mediaSelections.selection(
                    for: presentation.visitID,
                    available: presentation.mediaSources.map(\.cacheKey)
                )
            }
        }
        .onChange(of: selectedMediaKey) { _, key in
            mediaSelections?.select(key, for: presentation.visitID)
        }
        .onChange(of: presentation.mediaSources.map(\.cacheKey)) { _, keys in
            if let selectedMediaKey, keys.contains(selectedMediaKey) { return }
            selectedMediaKey = keys.first
        }
    }

    private func openSelectedMedia() {
        guard let selectedMediaKey else {
            onOpen()
            return
        }
        if let onMediaOpen {
            onMediaOpen(selectedMediaKey)
        } else {
            onOpen()
        }
    }
}

enum MugshotFeedMediaLoadingPolicy {
    static func loadedIndices(count: Int, selectedIndex: Int) -> Set<Int> {
        guard count > 0 else { return [] }
        let current = min(max(selectedIndex, 0), count - 1)
        return Set(max(current - 1, 0)...min(current + 1, count - 1))
    }
}

struct MugshotFeedMediaCarousel: View {
    let sources: [MugshotPostMediaSource]
    @Binding var selectedMediaKey: String?
    @Environment(\.mugshotImageSizeReporter) private var reportCoverSize

    var body: some View {
        let resolvedSources = sources.isEmpty
            ? [MugshotPostMediaSource.placeholder(usesMugsyFallback: false, stableID: "feed")]
            : sources
        ZStack(alignment: .topTrailing) {
            TabView(selection: $selectedMediaKey) {
                ForEach(Array(resolvedSources.enumerated()), id: \.element.cacheKey) { index, source in
                    Group {
                        if loadedIndices.contains(index) {
                            MugshotPostMediaImage(source: source)
                                .environment(
                                    \.mugshotImageSizeReporter,
                                    index == 0 ? reportCoverSize : nil
                                )
                        } else {
                            Color.sandBeige.opacity(0.72)
                                .accessibilityHidden(true)
                        }
                    }
                        .tag(Optional(source.cacheKey))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            if resolvedSources.count > 1 {
                HStack(spacing: 4) {
                    ForEach(resolvedSources, id: \.cacheKey) { source in
                        Circle()
                            .fill(source.cacheKey == selectedMediaKey ? Color.foamWhite : Color.foamWhite.opacity(0.46))
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.28), in: Capsule())
                .padding(12)
                .accessibilityLabel("Photo \(selectedIndex + 1) of \(resolvedSources.count)")
            }
        }
    }

    private var selectedIndex: Int {
        max(sources.firstIndex { $0.cacheKey == selectedMediaKey } ?? 0, 0)
    }

    private var loadedIndices: Set<Int> {
        MugshotFeedMediaLoadingPolicy.loadedIndices(
            count: sources.count,
            selectedIndex: selectedIndex
        )
    }
}
