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
    let ratings: SipCardRatings
    let caption: String?
    let authorName: String
    let username: String
    let avatarURL: String?
    let timestamp: String
    let recommendation: String?
    let recommendationSystemImage: String
    let hasReactions: Bool
    let isSaved: Bool

    var byline: String {
        [locationDetail, timestamp].compactMap { $0 }.joined(separator: "  ·  ")
    }
}

extension EnvironmentValues {
    @Entry var feedPostHeight: CGFloat = 590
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
    var onAuthorTap: (() -> Void)?
    var onCafeTap: (() -> Void)?
    var onMediaOpen: ((String) -> Void)?
    var onSave: (() -> Void)?
    var onDoubleTap: (() -> Void)?
    @ViewBuilder let footer: () -> Footer

    @Environment(\.feedMediaSelections) private var mediaSelections
    @Environment(\.feedPostHeight) private var postHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var selectedMediaKey: String?
    @State private var heartPulse: UUID?
    @State private var showsReason = false

    private var page: Int {
        presentation.mediaSources.firstIndex { $0.cacheKey == selectedMediaKey } ?? 0
    }

    private var mediaHeight: CGFloat {
        let captionHeight: CGFloat = presentation.caption == nil ? 0 : 51
        let peopleHeight: CGFloat = presentation.hasReactions ? 26 : 0
        return max(220, postHeight - captionHeight - peopleHeight - 44)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            photo
            if let caption = presentation.caption {
                FeedCaption(caption: caption, action: openSelectedMedia)
                    .padding(.horizontal, 15)
                    .padding(.top, 7)
                    .frame(minHeight: 51, alignment: .top)
            }
            footer()
        }
        .frame(maxWidth: .infinity)
        .background(Color.creamWhite)
        .foregroundStyle(Color.espressoBrown)
        .accessibilityIdentifier("feed.visitCard.\(presentation.visitID.uuidString)")
        .onAppear {
            let keys = presentation.mediaSources.map(\.cacheKey)
            selectedMediaKey = mediaSelections?.selection(for: presentation.visitID, available: keys)
                ?? selectedMediaKey ?? keys.first
        }
        .onChange(of: selectedMediaKey) { _, key in
            mediaSelections?.select(key, for: presentation.visitID)
        }
        .onChange(of: presentation.mediaSources.map(\.cacheKey)) { _, keys in
            if let selectedMediaKey, keys.contains(selectedMediaKey) { return }
            selectedMediaKey = keys.first
        }
        .alert("Why this sip?", isPresented: $showsReason) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(presentation.recommendation ?? "")
        }
    }

    private var photo: some View {
        MugshotFeedMediaCarousel(sources: presentation.mediaSources, selectedMediaKey: $selectedMediaKey)
            .frame(height: mediaHeight)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: likePhoto)
            .onTapGesture(perform: openSelectedMedia)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Open \(presentation.drinkName) at \(presentation.locationName)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openSelectedMedia() }
            .overlay(alignment: .top) { author }
            .overlay(alignment: .bottom) { names }
            .overlay(alignment: .bottom) {
                if presentation.mediaSources.count > 1 { pageControl }
            }
            .overlay {
                if heartPulse != nil {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 86))
                        .foregroundStyle(Color.mugshotMint)
                        .shadow(color: Color.espressoBrown.opacity(0.3), radius: 14)
                        .transition((motionOverride ?? reduceMotion) ? .opacity : .scale.combined(with: .opacity))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .task(id: heartPulse) {
                guard heartPulse != nil else { return }
                do { try await Task.sleep(for: .milliseconds(620)) } catch { return }
                withAnimation(.easeOut(duration: 0.15)) { heartPulse = nil }
            }
            .onDisappear { heartPulse = nil }
    }

    private var author: some View {
        LinearGradient(stops: [
            .init(color: Color.espressoBrown.opacity(0.77), location: 0),
            .init(color: Color.espressoBrown.opacity(0.44), location: 0.52),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .frame(height: 108)
        .allowsHitTesting(false)
        .overlay(alignment: .top) {
            HStack(spacing: 10) {
                Button(action: onAuthorTap ?? onOpen) {
                    HStack(spacing: 10) {
                        MugshotAvatar(name: presentation.authorName, size: 37, imageURL: presentation.avatarURL)
                            .overlay(Circle().strokeBorder(Color.foamWhite.opacity(0.88), lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(presentation.authorName).font(.system(size: 16, weight: .semibold))
                            Text(presentation.byline).font(.system(size: 13, weight: .medium))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("\(presentation.authorName), @\(presentation.username), \(presentation.byline)")
                .accessibilityHint(onAuthorTap == nil ? "Opens this sip" : "Opens this creator’s profile")
                Spacer(minLength: 0)
                if presentation.mediaSources.count > 1 {
                    Text("\(page + 1)/\(presentation.mediaSources.count)")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Color.espressoBrown.opacity(0.56), in: Capsule())
                        .fixedSize().accessibilityHidden(true)
                }
                Menu {
                    if let onSave {
                        Button(presentation.isSaved ? "Unsave cafe" : "Save cafe",
                               systemImage: presentation.isSaved ? "bookmark.slash" : "bookmark",
                               action: onSave)
                    }
                    Button("View sip", systemImage: "cup.and.saucer", action: openSelectedMedia)
                    if let onCafeTap {
                        Button("View cafe", systemImage: "storefront", action: onCafeTap)
                    }
                    if presentation.recommendation != nil {
                        Button("Why this sip?", systemImage: presentation.recommendationSystemImage) {
                            showsReason = true
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More options for \(presentation.drinkName)")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.foamWhite)
            .shadow(color: Color.espressoBrown.opacity(0.52), radius: 3, y: 1)
            .padding(.leading, 15).padding(.trailing, 6).padding(.top, 10)
        }
    }

    private var names: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: Color.espressoBrown.opacity(0.25), location: 0.26),
            .init(color: Color.espressoBrown.opacity(0.74), location: 0.70),
            .init(color: Color.espressoBrown.opacity(0.81), location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .frame(height: 136)
        .allowsHitTesting(false)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 3) {
                inlineRating(presentation.drinkName, rating: presentation.ratings.sip, drink: true)
                    .allowsHitTesting(false)
                if let onCafeTap {
                    Button(action: onCafeTap) {
                        inlineRating(presentation.locationName, rating: presentation.ratings.cafe, drink: false)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -12.5)
                    .accessibilityIdentifier("feed.cafe")
                    .accessibilityHint("Opens cafe details")
                } else {
                    inlineRating(presentation.locationName, rating: presentation.ratings.cafe, drink: false)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 17)
            .foregroundStyle(Color.foamWhite)
            .shadow(color: Color.espressoBrown.opacity(0.4), radius: 3, y: 1)
        }
    }

    private func inlineRating(_ title: String, rating: Double?, drink: Bool) -> some View {
        HStack(spacing: drink ? 10 : 8) {
            Text(title)
                .font(drink ? .system(size: 27, design: .serif) : .system(size: 15, weight: .medium))
                .tracking(drink ? -0.35 : 0)
                .lineLimit(1).minimumScaleFactor(0.8)
            if let rating, rating > 0 {
                Capsule().fill(Color.mugshotMint).frame(width: 1.25, height: drink ? 19 : 13)
                Text(rating.formatted(.number.precision(.fractionLength(1))))
                    .font(.system(size: drink ? 21 : 16, weight: .semibold))
                    .monospacedDigit().fixedSize()
                    .accessibilityLabel(drink ? "Sip rating" : "Cafe rating")
                    .accessibilityValue("\(rating.formatted()) out of five")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var pageControl: some View {
        Button { advance(1) } label: {
            HStack(spacing: 5) {
                ForEach(presentation.mediaSources.indices, id: \.self) { index in
                    Circle().fill(Color.foamWhite.opacity(index == page ? 1 : 0.46))
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .padding(.top, 24)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo \(page + 1) of \(presentation.mediaSources.count)")
        .accessibilityAdjustableAction { direction in
            advance(direction == .increment ? 1 : -1)
        }
    }

    private func advance(_ offset: Int) {
        let sources = presentation.mediaSources
        guard !sources.isEmpty else { return }
        withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
            selectedMediaKey = sources[(page + sources.count + offset) % sources.count].cacheKey
        }
    }

    private func likePhoto() {
        guard let onDoubleTap else { return }
        onDoubleTap()
        withAnimation((motionOverride ?? reduceMotion) ? nil : .spring(response: 0.28, dampingFraction: 0.65)) {
            heartPulse = UUID()
        }
    }

    private func openSelectedMedia() {
        if let selectedMediaKey, let onMediaOpen {
            onMediaOpen(selectedMediaKey)
        } else {
            onOpen()
        }
    }
}

private struct FeedCaption: View {
    let caption: String
    let action: () -> Void
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var fontSize: CGFloat = 14.5

    var body: some View {
        let preview = MugshotCaptionTruncation.truncatedText(
            caption, width: width, font: UIFont.systemFont(ofSize: fontSize)
        )
        Button(action: action) {
            label(preview)
                .font(.system(size: fontSize))
                .lineSpacing(1)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.top, 2)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityLabel(caption)
        .accessibilityHint("Opens the full sip")
        .accessibilityIdentifier(preview == nil ? "feed.caption" : "feed.caption.more")
    }

    private func label(_ preview: String?) -> Text {
        guard let preview else { return Text(MentionTextFormatter.attributedString(for: caption)) }
        let prefix = String(preview.dropLast(MugshotCaptionTruncation.suffix.count))
        return Text(MentionTextFormatter.attributedString(for: prefix))
            + Text(MugshotCaptionTruncation.suffix).foregroundColor(.mugshotSageText)
    }
}

enum MugshotFeedMediaLoadingPolicy {
    static func loadedIndices(count: Int, selectedIndex: Int) -> Set<Int> {
        guard count > 0 else { return [] }
        let current = min(max(selectedIndex, 0), count - 1)
        return Set(max(current - 1, 0)...min(current + 1, count - 1))
    }
}

private struct MugshotFeedMediaCarousel: View {
    let sources: [MugshotPostMediaSource]
    @Binding var selectedMediaKey: String?

    var body: some View {
        if sources.count < 2 {
            MugshotPostMediaImage(source: sources.first ?? .placeholder(usesMugsyFallback: false, stableID: "feed"))
        } else {
            let selectedIndex = sources.firstIndex { $0.cacheKey == selectedMediaKey } ?? 0
            let loadedIndices = MugshotFeedMediaLoadingPolicy.loadedIndices(
                count: sources.count,
                selectedIndex: selectedIndex
            )
            TabView(selection: $selectedMediaKey) {
                ForEach(Array(sources.enumerated()), id: \.element.cacheKey) { index, source in
                    Group {
                        if loadedIndices.contains(index) {
                            MugshotPostMediaImage(source: source)
                        } else {
                            Color.sandBeige.opacity(0.72)
                                .accessibilityHidden(true)
                        }
                    }
                    .tag(Optional(source.cacheKey))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }
}
