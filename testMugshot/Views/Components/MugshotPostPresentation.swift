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

    var links: SipPostLinks? = nil
    var onJournal: ((SipDetailJournalSide, String?) -> Void)? = nil
    var onLikers: (() -> Void)? = nil
    var onSend: (() -> Void)? = nil
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var coverRatio: CGFloat?
    @State private var width: CGFloat = 357

    private var ratio: CGFloat {
        coverRatio ?? presentation.mediaSources.first.flatMap {
            MugshotPostAspectRatioCache.shared.ratio(for: $0.cacheKey)
        } ?? MugshotPostAspectRatioPolicy.fallback
    }

    private var hasPhoto: Bool {
        guard let first = presentation.mediaSources.first else { return false }
        if case .placeholder = first { return false }
        return true
    }

    private var wordsFirst: Bool {
        // The dock floats over the safe area. Keep the photo first when
        // both scores fit, and lead with the order on short screens.
        ratio <= 0.84 && (postHeight < width / ratio + 126 || textSize >= .xxLarge)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            author
            if hasPhoto && !wordsFirst { photo }
            names
            if let caption = presentation.caption {
                FeedCaption(caption: caption, action: openSelectedMedia)
            }
            if hasPhoto && wordsFirst { photo.padding(.top, 10) }
            // Apply the gap once, even when the footer contains a reaction preview.
            VStack(alignment: .leading, spacing: 0) { footer() }
                .padding(.top, presentation.caption != nil && !(hasPhoto && wordsFirst) ? 2 : 6)
            links?.actions
            Divider().padding(.top, 11)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .padding(.horizontal, 18)
        .background(Color.creamWhite)
        .foregroundStyle(Color.espressoBrown)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feed.visitCard.\(presentation.visitID.uuidString)")
        .onAppear {
            let keys = presentation.mediaSources.map(\.cacheKey)
            selectedMediaKey = mediaSelections?.selection(for: presentation.visitID, available: keys)
                ?? selectedMediaKey ?? keys.first
        }
        .onChange(of: selectedMediaKey) { _, key in
            mediaSelections?.select(key, for: presentation.visitID)
        }
        .onChange(of: presentation.mediaSources.map(\.cacheKey)) { from, keys in
            if from.first != keys.first { coverRatio = nil }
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
        let previewRatio = FeedViewport.photoRatio(
            original: ratio, width: width, postHeight: postHeight, hasCaption: presentation.caption != nil
        )
        return Color.sandBeige
            .aspectRatio(previewRatio, contentMode: .fit)
            .overlay {
                MugshotFeedMediaCarousel(sources: presentation.mediaSources, selectedMediaKey: $selectedMediaKey)
                    .environment(\.mugshotImageSizeReporter, { size in
                        guard let key = presentation.mediaSources.first?.cacheKey,
                              size.width > 0, size.height > 0 else { return }
                        let value = MugshotPostAspectRatioPolicy.ratio(for: size)
                        MugshotPostAspectRatioCache.shared.store(value, for: key)
                        if coverRatio != value { coverRatio = value }
                    })
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: likePhoto)
            .onTapGesture(perform: openSelectedMedia)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Open \(presentation.drinkName) at \(presentation.locationName)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openSelectedMedia() }
            .overlay(alignment: .topTrailing) {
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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button(action: onAuthorTap ?? onOpen) {
                    HStack(spacing: 9) {
                        MugshotAvatar(name: presentation.authorName, size: 42, imageURL: presentation.avatarURL)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(presentation.authorName).font(.callout.weight(.semibold))
                            Text(presentation.timestamp).font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(onAuthorTap == nil ? "Opens the post" : "Opens the profile")
                Spacer(minLength: 0)
                if textSize < .xxLarge { links?.header }
                Menu {
                    Button(action: openSelectedMedia) { Label("Open post", systemImage: "cup.and.saucer") }
                    if let onSend { Button(action: onSend) { Label("Send to a friend", systemImage: "paperplane") } }
                    if let onSave {
                        Button(action: onSave) {
                            Label(presentation.isSaved ? "Unsave cafe" : "Save cafe",
                                  systemImage: presentation.isSaved ? "bookmark.slash" : "bookmark")
                        }
                    }
                    if let onLikers { Button(action: onLikers) { Label("See reactions", systemImage: "heart") } }
                    if presentation.recommendation != nil {
                        Button { showsReason = true } label: { Label("Why this sip?", systemImage: "info.circle") }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold))
                        .foregroundStyle(Color.roastBrown)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("More options for \(presentation.drinkName)")
                .padding(.trailing, -10)
            }
            if textSize >= .xxLarge { links?.header }
        }
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private var names: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 0) {
            layout {
                Button(action: openSelectedMedia) {
                    Text(presentation.drinkName)
                        .font(.system(.title2, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(hasPhoto ? presentation.drinkName :
                    "Open \(presentation.drinkName) at \(presentation.locationName)")
                .accessibilityHint("Opens the full post")
                grade(.sip, value: presentation.ratings.sip)
            }
            layout {
                Group {
                    if let onCafeTap {
                        Button(action: onCafeTap) {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin").accessibilityHidden(true)
                                Text(presentation.locationName).fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityHint("Opens the cafe")
                    } else {
                        Text(presentation.locationName).font(.subheadline).foregroundStyle(Color.roastBrown)
                            .padding(.bottom, 6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value = presentation.ratings.cafe { grade(.cafe, value: value) }
            }
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private func grade(_ side: SipDetailJournalSide, value: Double) -> some View {
        if (0.5...5).contains(value) {
            let label = side == .sip ? "Sip" : "Cafe"
            let score = value.formatted(.number.precision(.fractionLength(1)))
            Button {
                if let onJournal { onJournal(side, selectedMediaKey) } else { openSelectedMedia() }
            } label: {
                HStack(spacing: 5) {
                    Text(label).font(.footnote.weight(.medium))
                    Image(systemName: "star.fill").font(.caption)
                        .foregroundStyle(side == .sip ? Color.roastBrown : .mugshotSageText)
                    Text(score).font(.callout.weight(.semibold)).monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption2)
                }
                .fixedSize()
                .foregroundStyle(Color.roastBrown)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(label) \(score) out of five")
            .accessibilityHint("Opens the post and any shared \(label.lowercased()) details")
            .accessibilityIdentifier("feed.rating.\(side.rawValue)")
        }
    }

    private var pageControl: some View {
        Button { advance(1) } label: {
            Text("\(page + 1) / \(presentation.mediaSources.count)")
                .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Color.foamWhite)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.espressoBrown.opacity(0.66), in: Capsule())
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .padding(.trailing, 8)
        .buttonStyle(.plain)
        .accessibilityLabel("Photo \(page + 1) of \(presentation.mediaSources.count)")
        .accessibilityAdjustableAction { direction in advance(direction == .increment ? 1 : -1) }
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
    @ScaledMetric(relativeTo: .subheadline) private var fontSize: CGFloat = 16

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
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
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
        var prefix = String(preview.dropLast(MugshotCaptionTruncation.suffix.count))
        while prefix.last == "." || prefix.last == "…" { prefix.removeLast() }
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
    @Environment(\.mugshotImageSizeReporter) private var reportSize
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
                                .environment(\.mugshotImageSizeReporter, index == 0 ? reportSize : nil)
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
