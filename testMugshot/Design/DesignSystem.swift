//
//  DesignSystem.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI

// Native translation of the Claude Design Mugshot handoff.
struct DesignSystem {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 8
        static let control: CGFloat = 12
        static let card: CGFloat = 16
        static let heroCard: CGFloat = 20
        static let sheet: CGFloat = 24
        static let pill: CGFloat = 999
    }

    enum Motion {
        static let fast = Animation.easeOut(duration: 0.15)
        static let base = Animation.easeOut(duration: 0.20)
        static let slow = Animation.easeOut(duration: 0.25)
        static let pressScale: CGFloat = 0.98
    }

    // Legacy aliases used throughout the existing app.
    static let cornerRadius: CGFloat = Radius.control
    static let smallCornerRadius: CGFloat = Radius.small
    static let largeCornerRadius: CGFloat = Radius.card
    static let padding: CGFloat = Space.md
    static let smallPadding: CGFloat = Space.xs
    static let largePadding: CGFloat = Space.xl

    static let cardShadow = Shadow(color: .black.opacity(0.08), radius: 12, x: 0, y: 4)
    static let subtleShadow = Shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
    static let overlayShadow = Shadow(color: .black.opacity(0.12), radius: 30, x: 0, y: 12)
    
    struct Shadow {
        let color: Color
        let radius: CGFloat
        let x: CGFloat
        let y: CGFloat
    }
}

struct MugshotDisplayText: ViewModifier {
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .title)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .regular, design: .serif))
            .tracking(-0.2)
    }
}

struct CardStyle: ViewModifier {
    var radius: CGFloat = DesignSystem.Radius.card
    var shadow: DesignSystem.Shadow = DesignSystem.cardShadow

    func body(content: Content) -> some View {
        content
            .background(Color.foamWhite)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.mugshotLine, lineWidth: 1)
            )
            .shadow(
                color: shadow.color,
                radius: shadow.radius,
                x: shadow.x,
                y: shadow.y
            )
    }
}

struct MugshotGlassSurfaceStyle: ViewModifier {
    var radius: CGFloat = DesignSystem.Radius.card
    var tint: Color = .foamWhite
    var stroke: Color = Color.foamWhite.opacity(0.42)
    var shadow: DesignSystem.Shadow = DesignSystem.cardShadow
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        if #available(iOS 26.0, *) {
            if interactive {
                content
                    .background(tint.opacity(0.24), in: shape)
                    .glassEffect(.regular.tint(tint.opacity(0.18)).interactive(), in: .rect(cornerRadius: radius))
                    .overlay(shape.stroke(stroke, lineWidth: 1))
                    .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
            } else {
                content
                    .background(tint.opacity(0.24), in: shape)
                    .glassEffect(.regular.tint(tint.opacity(0.18)), in: .rect(cornerRadius: radius))
                    .overlay(shape.stroke(stroke, lineWidth: 1))
                    .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(tint.opacity(0.18), in: shape)
                .overlay(shape.stroke(Color.mugshotLine.opacity(0.82), lineWidth: 1))
                .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
        }
    }
}

struct MugshotGlassCircleStyle: ViewModifier {
    var tint: Color = .mugshotSage
    var stroke: Color = Color.foamWhite.opacity(0.54)
    var shadow: DesignSystem.Shadow = DesignSystem.cardShadow
    var interactive = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content
                    .background(tint.opacity(0.34), in: Circle())
                    .glassEffect(.regular.tint(tint.opacity(0.34)).interactive(), in: .circle)
                    .overlay(Circle().stroke(stroke, lineWidth: 1))
                    .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
            } else {
                content
                    .background(tint.opacity(0.34), in: Circle())
                    .glassEffect(.regular.tint(tint.opacity(0.34)), in: .circle)
                    .overlay(Circle().stroke(stroke, lineWidth: 1))
                    .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .background(tint.opacity(0.82), in: Circle())
                .overlay(Circle().stroke(stroke, lineWidth: 1))
                .shadow(color: shadow.color, radius: shadow.radius, x: shadow.x, y: shadow.y)
        }
    }
}

extension View {
    func mugshotDisplay(size: CGFloat) -> some View {
        modifier(MugshotDisplayText(size: size))
    }

    func cardStyle(
        radius: CGFloat = DesignSystem.Radius.card,
        shadow: DesignSystem.Shadow = DesignSystem.cardShadow
    ) -> some View {
        modifier(CardStyle(radius: radius, shadow: shadow))
    }

    func mugshotGlassSurface(
        radius: CGFloat = DesignSystem.Radius.card,
        tint: Color = .foamWhite,
        stroke: Color = Color.foamWhite.opacity(0.42),
        shadow: DesignSystem.Shadow = DesignSystem.cardShadow,
        interactive: Bool = false
    ) -> some View {
        modifier(MugshotGlassSurfaceStyle(
            radius: radius,
            tint: tint,
            stroke: stroke,
            shadow: shadow,
            interactive: interactive
        ))
    }

    func mugshotGlassCircle(
        tint: Color = .mugshotSage,
        stroke: Color = Color.foamWhite.opacity(0.54),
        shadow: DesignSystem.Shadow = DesignSystem.cardShadow,
        interactive: Bool = true
    ) -> some View {
        modifier(MugshotGlassCircleStyle(
            tint: tint,
            stroke: stroke,
            shadow: shadow,
            interactive: interactive
        ))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride

    func makeBody(configuration: Configuration) -> some View {
        let reduce = motionOverride ?? reduceMotion
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, DesignSystem.largePadding)
            .padding(.vertical, 13)
            .frame(minHeight: 48)
            .foregroundStyle(isEnabled ? Color.foamWhite : Color.roastBrown)
            .background(isEnabled ? Color.mugshotSageText : Color.sandBeige,
                        in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? DesignSystem.Motion.pressScale : 1)
            .animation(reduce ? nil : DesignSystem.Motion.fast, value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride

    func makeBody(configuration: Configuration) -> some View {
        let reduce = motionOverride ?? reduceMotion
        let shape = RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, DesignSystem.largePadding)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? Color.sandBeige : Color.foamWhite, in: shape)
            .foregroundStyle(configuration.role == .destructive ? Color.red : Color.espressoBrown)
            .overlay { shape.stroke(Color.mugshotLine) }
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduce ? DesignSystem.Motion.pressScale : 1)
            .animation(reduce ? nil : DesignSystem.Motion.fast, value: configuration.isPressed)
    }
}

struct MugshotIconButton: View {
    let systemName: String
    var size: CGFloat = 38
    var isActive = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(isActive ? .foamWhite : .espressoBrown)
                .frame(width: size, height: size)
                .background(isActive ? Color.mugshotSage : Color.foamWhite)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.mugshotLine, lineWidth: isActive ? 0 : 1)
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(systemName)
    }
}

struct MugshotScreenHeader<Trailing: View>: View {
    let title: String
    let titleIdentifier: String
    let subtitle: String?
    let subtitleLineLimit: Int?
    let subtitleMinimumScaleFactor: CGFloat
    let subtitleLayoutHeight: CGFloat?
    let subtitleLineSpacing: CGFloat
    @ViewBuilder var trailing: Trailing

    init(
        _ title: String,
        titleIdentifier: String? = nil,
        subtitle: String? = nil,
        subtitleLineLimit: Int? = nil,
        subtitleMinimumScaleFactor: CGFloat = 1,
        subtitleLayoutHeight: CGFloat? = nil,
        subtitleLineSpacing: CGFloat = 0,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.titleIdentifier = titleIdentifier ?? "mugshot.screen.title.\(title.lowercased())"
        self.subtitle = subtitle
        self.subtitleLineLimit = subtitleLineLimit
        self.subtitleMinimumScaleFactor = subtitleMinimumScaleFactor
        self.subtitleLayoutHeight = subtitleLayoutHeight
        self.subtitleLineSpacing = subtitleLineSpacing
        self.trailing = trailing()
    }

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let stacked = textSize >= .xxLarge && Trailing.self != EmptyView.self
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .mugshotDisplay(size: 30)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .foregroundColor(.espressoBrown)
                    .accessibilityIdentifier(titleIdentifier)

                if let subtitle {
                    Group {
                        if let subtitleLayoutHeight, textSize <= .large {
                            Text(subtitle)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(height: subtitleLayoutHeight, alignment: .top)
                        } else {
                            Text(subtitle)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .lineLimit(textSize > .large ? nil : subtitleLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(subtitleLineSpacing)
                    .minimumScaleFactor(subtitleMinimumScaleFactor)
                    .allowsTightening(subtitleMinimumScaleFactor < 1)
                }
            }

            if !stacked { Spacer(minLength: 8) }
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignSystem.Space.md)
        .padding(.top, DesignSystem.Space.sm)
        .padding(.bottom, DesignSystem.Space.xs)
    }
}

struct MugshotSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var icon: ((Option) -> String?)? = nil
    var accessibilityIdentifier: ((Option) -> String?)? = nil
    var selectedColor: Color = .foamWhite
    var stacksAtAccessibilitySizes = false

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride

    var body: some View {
        Group {
            if stacksAtAccessibilitySizes && textSize.isAccessibilitySize {
                optionsRow
            } else if textSize >= .xxLarge {
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        optionsRow
                    }
                    .onChange(of: selection, initial: true) { _, selected in
                        if options.contains(selected) {
                            reader.scrollTo(selected, anchor: .center)
                        }
                    }
                }
            } else {
                optionsRow
            }
        }
        .padding(4)
        .background(Color.sandBeige.opacity(0.78), in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
    }

    private var optionsRow: some View {
        let layout = stacksAtAccessibilitySizes && textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 6) {
                        if let iconName = icon?(option) {
                            Image(systemName: iconName)
                                .font(.system(size: 12, weight: .semibold))
                        }

                        Text(title(option))
                            .font(.footnote.weight(selection == option ? .semibold : .medium))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(selection == option ? Color.espressoBrown : Color.roastBrown)
                    .padding(.horizontal, textSize >= .xxLarge ? 10 : 2)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                    .background(selection == option ? selectedColor : Color.clear,
                                in: RoundedRectangle(cornerRadius: DesignSystem.Radius.small))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
                .accessibilityIdentifier(accessibilityIdentifier?(option) ?? "")
                .id(option)
            }
        }
    }
}

struct MugshotStatPill: View {
    let icon: String
    let value: String
    let label: String
    var accent = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(accent ? .foamWhite.opacity(0.86) : .tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(accent ? .foamWhite : .espressoBrown)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(accent ? Color.mugshotSage : Color.foamWhite)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(accent ? Color.clear : Color.mugshotLine, lineWidth: 1)
        )
        .shadow(
            color: DesignSystem.subtleShadow.color,
            radius: DesignSystem.subtleShadow.radius,
            x: DesignSystem.subtleShadow.x,
            y: DesignSystem.subtleShadow.y
        )
    }
}

struct MugshotTagChip: View {
    let title: String
    var icon: String?
    var isActive = false

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }

            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(.roastBrown)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(isActive ? Color.mugshotMint.opacity(0.34) : Color.sandBeige.opacity(0.55))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(isActive ? Color.mugshotSage.opacity(0.45) : Color.clear, lineWidth: 1)
        )
    }
}

struct MugshotFilterChip: View {
    let title: String
    var icon: String?
    var isSelected = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .foregroundColor(isSelected ? .foamWhite : .roastBrown.opacity(0.86))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(isSelected ? Color.mugshotSage : Color.foamWhite.opacity(0.92))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : Color.mugshotLine, lineWidth: 1)
            )
            .shadow(
                color: Color.black.opacity(isSelected ? 0.10 : 0.05),
                radius: isSelected ? 8 : 4,
                x: 0,
                y: isSelected ? 4 : 2
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct MugshotRatingBadge: View {
    let score: Double
    var onPhoto = false
    var label: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let label {
                Text(label)
                    .font(.system(size: 11, weight: .bold))
            }
            Image(systemName: "star.fill")
                .font(.system(size: 11, weight: .semibold))
            Text(String(format: "%.1f", score))
                .font(.system(size: 13, weight: .bold))
        }
        .foregroundColor(onPhoto ? .creamWhite : .espressoBrown)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(onPhoto ? Color.espressoBrown.opacity(0.72) : Color.mugshotMint.opacity(0.38))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(
                format: "%@ rated %.1f out of 5",
                label ?? "Mugshot",
                score
            )
        )
    }
}

struct MugshotAvatar: View {
    let name: String
    var size: CGFloat = 36
    var imageURL: String? = nil

    private var initial: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).first ?? "U").uppercased()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.mugshotMint)

            if let imageURL,
               imageURL.hasPrefix("asset://") {
                Image(String(imageURL.dropFirst("asset://".count)))
                    .resizable()
                    .scaledToFill()
            } else if let imageURL {
                ProtectedRemoteImage(storedValue: imageURL) { loaded in
                    if let loaded {
                        Image(uiImage: loaded)
                            .resizable()
                            .scaledToFill()
                    } else {
                        avatarInitial
                    }
                }
            } else {
                avatarInitial
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.foamWhite.opacity(0.72), lineWidth: 1))
    }

    private var avatarInitial: some View {
        Text(initial)
            .font(.system(size: max(12, size * 0.42), weight: .semibold))
            .foregroundColor(.espressoBrown)
    }
}

struct MugshotPersonChoice: View {
    let displayName: String
    let username: String
    let avatarURL: String?
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignSystem.Space.sm) {
                if !textSize.isAccessibilitySize {
                    MugshotAvatar(name: displayName, size: 38, imageURL: avatarURL)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName).font(.headline)
                    Text("@\(username)")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.mugshotSageText : Color.roastBrown)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(displayName), @\(username)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct MugshotProfileBanner: View {
    static let compactHeight: CGFloat = 112

    let imageURL: String?
    var height: CGFloat = 150

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.mugshotMint.opacity(0.56),
                    Color.mugshotLatte.opacity(0.62),
                    Color.sandBeige.opacity(0.72)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let imageURL,
               imageURL.hasPrefix("asset://") {
                Image(String(imageURL.dropFirst("asset://".count)))
                    .resizable()
                    .scaledToFill()
            } else if let imageURL {
                ProtectedRemoteImage(storedValue: imageURL) { loaded in
                    if let loaded {
                        Image(uiImage: loaded)
                            .resizable()
                            .scaledToFill()
                    } else {
                        EmptyView()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
    }
}

struct MugshotSectionTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MugshotActionTile: View {
    let title: String
    let systemImage: String
    var isSelected = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.espressoBrown)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(isSelected ? Color.mugshotMint.opacity(0.34) : Color.sandBeige.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
                        .stroke(isSelected ? Color.mugshotSage.opacity(0.72) : Color.clear, lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
    }
}

struct MugshotStatusCard: View {
    let title: String
    let message: String
    let systemImage: String
    var tone: Color = .mugshotSageText
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !textSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .font(.headline)
                    .foregroundStyle(tone)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.espressoBrown)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
    }
}

/// Place in a top safe-area inset so the form and keyboard stay usable
/// after a validation or storage failure, including at accessibility sizes.
struct MugshotFormError: View {
    let message: String
    let identifier: String
    var title = "Save issue"
    @State private var showingDetails = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            explanation
            Button { showingDetails = true } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "info.circle").accessibilityHidden(true)
                }
                .foregroundStyle(Color.roastBrown)
                .padding(.horizontal, DesignSystem.Space.md)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier)
            .accessibilityValue(message)
            .accessibilityHint("Shows the full message")
        }
        .frame(maxWidth: .infinity, maxHeight: 148, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.sandBeige)
        .alert(title, isPresented: $showingDetails) {
            Button("Close", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var explanation: some View {
        Label {
            Text(message)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        } icon: {
            Image(systemName: "exclamationmark.circle")
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color.roastBrown)
        .padding(.horizontal, DesignSystem.Space.md)
        .padding(.vertical, 12)
    }
}

struct MugshotSheetContainer<Content: View>: View {
    let maxHeightFraction: CGFloat
    @ViewBuilder var content: Content

    init(maxHeightFraction: CGFloat = 0.78, @ViewBuilder content: () -> Content) {
        self.maxHeightFraction = maxHeightFraction
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.espressoBrown.opacity(0.2))
                .frame(width: 52, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 8)

            content
        }
        .background(Color.creamWhite)
        .clipShape(RoundedCorner(radius: DesignSystem.Radius.sheet, corners: [.topLeft, .topRight]))
        .shadow(
            color: DesignSystem.overlayShadow.color,
            radius: DesignSystem.overlayShadow.radius,
            x: DesignSystem.overlayShadow.x,
            y: DesignSystem.overlayShadow.y
        )
        .frame(maxHeight: UIScreen.main.bounds.height * maxHeightFraction)
    }
}

/// A field in a presented sheet also contributes focus to its presenter.
/// Match the nearest form so the keyboard has exactly one dismissal action.
private extension FocusedValues {
    @Entry var mugshotInput: Namespace.ID?
}

private extension EnvironmentValues {
    @Entry var mugshotKeyboardScope: Namespace.ID?
}

private struct MugshotInput: ViewModifier {
    @Environment(\.mugshotKeyboardScope) private var scope

    @ViewBuilder
    func body(content: Content) -> some View {
        if let scope {
            content.focusedValue(\.mugshotInput, scope)
        } else {
            content
        }
    }
}

private struct MugshotKeyboardControls: ViewModifier {
    @Namespace private var scope
    @FocusedValue(\.mugshotInput) private var editing

    func body(content: Content) -> some View {
        content
            .environment(\.mugshotKeyboardScope, scope)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if editing == scope {
                    Button {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil, from: nil, for: nil
                        )
                    } label: {
                        Text("Done")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 56, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Dismisses the keyboard")
                    .accessibilityIdentifier("mugshot.keyboard.done")
                    .foregroundStyle(Color.mugshotSageText)
                    .padding(.horizontal, DesignSystem.Space.lg)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .background(Color.creamWhite)
                    .overlay(alignment: .top) { Divider() }
                }
            }
    }
}

extension View {
    func mugshotInput() -> some View {
        modifier(MugshotInput())
    }

    func mugshotKeyboardControls() -> some View {
        modifier(MugshotKeyboardControls())
    }
}

/// Keep the same options and binding when the system's side-by-side
/// picker label would leave too little room for the current value.
struct MugshotFormPicker<Selection: Hashable, Options: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    @Binding var selection: Selection
    let selectedTitle: String
    var alwaysStacked = false
    @ViewBuilder let options: () -> Options

    var body: some View {
        if alwaysStacked || textSize >= .xxLarge {
            Picker(selection: $selection, content: options) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.medium))
                            .accessibilityHidden(true)
                    }
                    Text(selectedTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            } currentValueLabel: {
                // The label above shows the value at full width.
                EmptyView()
            }
            .menuIndicator(.hidden)
        } else {
            Picker(title, selection: $selection, content: options)
        }
    }
}

struct MugshotFormValue: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let label: String
    let value: String

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline).foregroundStyle(Color.roastBrown)
                Text(value)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(label, value: value)
        }
    }
}

/// Include the inset around a single text input in its tap target.
/// Reuse the form's focus binding when Return advances to another field.
private struct MugshotInsetInput: ViewModifier {
    let externalFocus: FocusState<Bool>.Binding?
    @FocusState private var localFocus: Bool

    func body(content: Content) -> some View {
        let focus = externalFocus ?? $localFocus
        content
            .focused(focus)
            .mugshotInput()
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = true }
    }
}

struct MugshotFormFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundColor(.inputText)
            .tint(.mugshotSageText)
            .padding(13)
            .background(Color.inputBackground)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
                    .stroke(Color.mugshotSage, lineWidth: 1)
            )
    }
}

extension View {
    func mugshotInsetInput(focus: FocusState<Bool>.Binding? = nil) -> some View {
        modifier(MugshotInsetInput(externalFocus: focus))
    }

    func mugshotEditableFormField(focus: FocusState<Bool>.Binding? = nil) -> some View {
        mugshotFormField().mugshotInsetInput(focus: focus)
    }

    func mugshotFormField() -> some View {
        modifier(MugshotFormFieldStyle())
    }

    func mugshotSunkenPanel(radius: CGFloat = DesignSystem.Radius.card) -> some View {
        background(Color.sandBeige.opacity(0.58))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

// Custom text field style for Mugshot
struct MugshotTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .foregroundColor(.inputText)
            .tint(.mugshotSage)
    }
}

extension TextField {
    func mugshotStyle() -> some View {
        self
            .foregroundColor(.inputText)
            .tint(.mugshotSage)
            .accentColor(.mugshotSage)
    }
}
