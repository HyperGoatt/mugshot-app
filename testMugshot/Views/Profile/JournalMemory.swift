import SwiftUI

/// The archive timeline and People Hub pass only a display caption.
/// Private notes and raw reflections stay in detail.
struct JournalMemory<Artwork: View>: View {
    let date: Date
    let context: JournalEntryContext
    let audience: VisitVisibility?
    let score: Double
    var ownerRatings: SipCardRatings?
    let drink: String
    let place: String
    var locality: String?
    let caption: String?
    var mentions: [Mention] = []
    let onOpen: (() -> Void)?
    let onCafeTap: (() -> Void)?
    let cafeIdentifier: String?
    @ViewBuilder let artwork: () -> Artwork

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var widthClass

    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Space.sm) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    dateLine
                    Spacer(minLength: 0)
                    ratings
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    dateLine
                    ratings
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color.roastBrown)

            let stack = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
            stack {
                Rectangle().fill(Color.sandBeige)
                    .overlay { artwork() }
                    .frame(width: textSize.isAccessibilitySize ? nil : artworkWidth, height: artworkWidth * 1.12)
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                    .contentShape(Rectangle())
                    .accessibilityHint(onOpen == nil ? "" : "Opens \(drink)")
                    .accessibilityAction { onOpen?() }

                VStack(alignment: .leading, spacing: 3) {
                    Text(drink)
                        .font(.system(.title2, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if context == .cafe, let onCafeTap {
                        Button(action: onCafeTap) {
                            HStack(spacing: 6) {
                                location
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .accessibilityHidden(true)
                            }
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(cafeIdentifier ?? "journal.cafe")
                        .accessibilityLabel(place)
                        .accessibilityValue(locality == place ? "" : locality ?? "")
                        .accessibilityHint("Opens cafe details")
                    } else {
                        location
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let caption {
                MugshotExpandableCaption(caption: caption, mentions: mentions, usesDetailTypography: true)
                    .lineSpacing(2)
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(Color.espressoBrown)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }

    private var artworkWidth: CGFloat { widthClass == .regular ? 164 : 116 }

    private var dateLine: some View {
        Label {
            Text(date, format: .dateTime.month(.abbreviated).day().year())
        } icon: {
            Image(systemName: context.systemImage)
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityLabel(context.rawValue)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var ratings: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if let audience {
                Label(audience.rawValue, systemImage: audienceSymbol(audience))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Audience, \(audience.rawValue)")
            }
            if let ownerRatings {
                JournalCardScores(values: ownerRatings)
            } else if score > 0 {
                Label(String(format: "%.1f", score), systemImage: "star.fill")
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(format: "Mugshot score %.1f out of 5", score))
            } else {
                Text("Unrated")
            }
        }
    }

    private func audienceSymbol(_ value: VisitVisibility) -> String {
        switch value {
        case .private: "lock"
        case .friends: "person.2"
        case .everyone: "globe"
        }
    }

    private var location: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(place)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
            if let locality, locality != place {
                Text(locality)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The archive and reflection strips describe the drink below the image, so
/// a long name or an unavailable image never obscures the other.
struct JournalPhotoCaption: View {
    let entry: JournalEntryProjection
    @Environment(\.dynamicTypeSize) private var textSize

    // Size the strip from all captions, but defer each photo until the
    // first time it enters the viewport. Keep its loader across scrolling.
    @State private var hasBeenVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Color.sandBeige
                .overlay {
                    if hasBeenVisible {
                        RemotePhotoImageView(
                            urlString: entry.summary.visit.posterPhotoURL,
                            placeholderSystemName: "cup.and.saucer.fill",
                            contentMode: .fill
                        )
                    } else {
                        ProgressView().tint(Color.mugshotSageText)
                    }
                }
                .frame(height: textSize.isAccessibilitySize ? 126 : 108)
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
            Text(entry.date.formatted(.dateTime.month(.abbreviated).day()))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.roastBrown)
            Text(entry.summary.visit.drinkDisplayName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: textSize.isAccessibilitySize ? 245 : 145, alignment: .topLeading)
        .onScrollVisibilityChange(threshold: 0.01) { visible in
            if visible { hasBeenVisible = true }
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }
}
