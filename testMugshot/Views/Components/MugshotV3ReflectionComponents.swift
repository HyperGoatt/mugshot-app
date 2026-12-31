import SwiftUI

/// Human-language importance options shared by the V3 UI Lab and production composer.
protocol MugshotV3ImportanceOption: CaseIterable, Identifiable, Equatable {
    var title: String { get }
    var weight: Double { get }
}

extension SipCriterionImportance: MugshotV3ImportanceOption {
    var postArrow: String? {
        switch self {
        case .less: "arrow.down"
        case .normal: nil
        case .more: "arrow.up.right"
        case .most: "arrow.up"
        }
    }
}

#if DEBUG
extension V3LabImportance: MugshotV3ImportanceOption {}
#endif

/// Keep the V3 half-star gesture and its adjustable accessibility action.
struct MugshotV3HalfStarRating: View {
    @Binding var rating: Double
    var label: String? = nil
    var starSize: CGFloat = 28
    var spacing: CGFloat = 6
    var isInteractive = true
    var compact = false
    var minimumScore = 0.0
    var accessibilityIdentifier: String? = nil

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<5, id: \.self) { index in
                star(at: index)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? "Rating")
        .accessibilityValue(String(format: "%.1f out of 5", rating))
        .accessibilityHint(isInteractive ? "Swipe up or down to change by half a star" : "")
        .accessibilityAdjustableAction { direction in
            guard isInteractive else { return }
            switch direction {
            case .increment:
                rating = max(minimumScore, min(5, (floor(rating * 2) + 1) / 2))
            case .decrement:
                rating = max(minimumScore, (ceil(rating * 2) - 1) / 2)
            @unknown default:
                break
            }
        }
        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifier))
    }

    private func fillFraction(for index: Int) -> CGFloat {
        CGFloat(min(1, max(0, rating - Double(index))))
    }

    private func star(at index: Int) -> some View {
        ZStack {
            Image(systemName: "star")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.mugshotSageText)

            Image(systemName: "star.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.mugshotSageText)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: starSize * fillFraction(for: index))
                }
        }
        .frame(width: starSize, height: starSize)
        .frame(width: hitTargetWidth, height: 44)
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture(coordinateSpace: .local)
                .onEnded { value in
                    guard isInteractive else { return }
                    let tappedScore = Double(index) + (value.location.x < hitTargetWidth / 2 ? 0.5 : 1)
                    rating = max(minimumScore, tappedScore)
                }
        )
    }

    private var hitTargetWidth: CGFloat {
        compact ? 36 : max(44, starSize + 10)
    }
}

/// On iOS 18 a drag within a tall plain button can release on that same
/// button after the scroll view moves. Require a tap for these two actions.
struct MugshotCriterionButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26, *) {
            Button(configuration).buttonStyle(.plain)
        } else {
            CriterionLabel(configuration: configuration)
        }
    }

    private struct CriterionLabel: View {
        let configuration: PrimitiveButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @GestureState private var isPressed = false

        var body: some View {
            configuration.label
                .opacity(isPressed ? 0.65 : 1)
                .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { _ in
                    if isEnabled { configuration.trigger() }
                })
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: .infinity, maximumDistance: 10)
                        .updating($isPressed) { pressed, state, _ in state = pressed }
                )
                .accessibilityRepresentation {
                    Button(configuration).buttonStyle(.plain)
                }
        }
    }
}

/// A criterion keeps its identity when the title and actions reflow.
struct MugshotV3CriterionRow<Importance: MugshotV3ImportanceOption>: View {
    let title: String
    let systemImage: String
    @Binding var rating: Double
    @Binding var importance: Importance
    @Binding var isPinned: Bool
    var accessibilityBaseIdentifier: String? = nil
    var compact = false
    var onRename: (() -> Void)? = nil
    var onRemove: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @State private var showsImportancePicker = false
    @State private var showsRemoveConfirmation = false

    var body: some View {
        let row = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 4) {
            row {
                Button {
                    onRename?()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: systemImage)
                            .foregroundStyle(Color.mugshotSageText)
                            .accessibilityHidden(true)
                        Text(title)
                            .fixedSize(horizontal: false, vertical: true)
                        if onRename != nil {
                            Image(systemName: "pencil")
                                .font(.footnote)
                                .accessibilityHidden(true)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MugshotCriterionButtonStyle())
                .disabled(onRename == nil)
                .accessibilityLabel(onRename == nil ? title : "Rename \(title)")

                HStack(spacing: 4) {
                    Button {
                        withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
                            isPinned.toggle()
                        }
                    } label: {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .foregroundStyle(isPinned ? Color.mugshotSageText : Color.roastBrown)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPinned ? "Unpin \(title)" : "Pin \(title) for future sips")
                    .accessibilityValue(isPinned ? "Pinned" : "Not pinned")
                    .accessibilityHint("Pinning keeps this criterion in future sips")
                    .modifier(OptionalAccessibilityIdentifier(identifier: controlIdentifier("pin")))

                    Button {
                        showsRemoveConfirmation = true
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.roastBrown)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(title)")
                    .modifier(OptionalAccessibilityIdentifier(identifier: controlIdentifier("remove")))
                }
                .font(.system(size: 16, weight: .medium))
            }

            if compact {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        ratingControl
                        Spacer(minLength: 0)
                        importanceButton
                        ratingValue
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        ratingControl
                        HStack { importanceButton; Spacer(); ratingValue }
                    }
                }
            } else {
                row {
                    ratingControl
                    if textSize < .xxLarge { Spacer(minLength: 0) }
                    ratingValue
                }
                row {
                    Text(rating > 0 ? "How well this worked for you" : "Tap a star when it matters")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    importanceButton
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 2 : 12)
        .background(Color.foamWhite)
        .alert("Remove \(title)?", isPresented: $showsRemoveConfirmation) {
            Button("Remove", role: .destructive, action: onRemove)
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("You can always add this criterion again later.")
        }
    }

    private var ratingControl: some View {
        MugshotV3HalfStarRating(
            rating: $rating,
            label: "\(title) rating",
            starSize: compact ? 21 : 26,
            spacing: compact ? 0 : 3,
            compact: compact,
            minimumScore: 0.5,
            accessibilityIdentifier: controlIdentifier("rating")
        )
    }

    private var ratingValue: some View {
        Text(String(format: "%.1f", rating))
            .font(.headline.monospacedDigit())
            .foregroundStyle(compact ? Color.mugshotSageText : Color.espressoBrown)
            .fixedSize()
    }

    private var importanceButton: some View {
        Button {
            showsImportancePicker = true
        } label: {
            HStack(spacing: 5) {
                Text(importance.title)
                Image(systemName: compact ? "chevron.down" : "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .font(.footnote.weight(.semibold))
            .foregroundColor(compact ? .mugshotSageText : .espressoBrown)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: compact ? 32 : 44)
            .background(Color.mugshotMint.opacity(0.24))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.mugshotMint.opacity(0.72), lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Importance: \(importance.title)")
        .accessibilityValue(importance.title)
        .modifier(OptionalAccessibilityIdentifier(identifier: controlIdentifier("importance")))
        .popover(isPresented: $showsImportancePicker, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text("How much did this matter?")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.espressoBrown)
                    .padding(.bottom, 3)

                ForEach(Importance.allCases.sorted { $0.weight < $1.weight }) { option in
                    Button {
                        withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
                            importance = option
                            showsImportancePicker = false
                        }
                    } label: {
                        HStack {
                            Text(option.title)
                                .font(.system(size: 13, weight: .semibold))
                            if let arrow = SipCriterionImportance(weight: option.weight).postArrow {
                                Image(systemName: arrow)
                                    .font(.footnote.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            Spacer()
                            if importance == option {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .foregroundColor(importance == option ? .foamWhite : .espressoBrown)
                        .padding(.horizontal, 12)
                        .frame(width: 196)
                        .frame(minHeight: 44)
                        .background(importance == option ? Color.mugshotSageText : Color.foamWhite)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("logASipV3.importance.\(String(describing: option.id).lowercased())")
                }

            }
            .padding(12)
            .background(Color.creamWhite)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func controlIdentifier(_ control: String) -> String? {
        accessibilityBaseIdentifier.map { "\($0).\(control)" }
    }
}

/// Shared by the V3 composer and the Debug lab.
struct MugshotV3SuggestionChip: View {
    let title: String
    let systemImage: String
    var isAdded = false
    var accessibilityIdentifier: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.footnote.weight(.semibold))
                Image(systemName: isAdded ? "checkmark" : "plus")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(isAdded ? .foamWhite : .espressoBrown)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(isAdded ? Color.mugshotSageText : Color.foamWhite)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isAdded ? Color.clear : Color.mugshotLine, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        .accessibilityLabel(isAdded ? "\(title) criterion already added" : "Add \(title) criterion")
        .accessibilityAddTraits(isAdded ? .isSelected : [])
        .modifier(OptionalAccessibilityIdentifier(identifier: accessibilityIdentifier))
    }
}

/// The exact advisory-score card approved in the Log a Sip V3 UI Lab.
struct MugshotV3ScoreGuidanceCard: View {
    let suggestedScore: Double
    let currentScore: Double
    var onUse: () -> Void

    private var scoresDiffer: Bool {
        abs(suggestedScore - currentScore) >= 0.05
    }

    var body: some View {
        HStack(spacing: 13) {
            VStack(spacing: 1) {
                Text(suggestedScore, format: .number.precision(.fractionLength(1)))
                    .mugshotDisplay(size: 28)
                    .monospacedDigit()
                Text("SUGGESTED")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(0.9)
            }
            .foregroundColor(.espressoBrown)
            .frame(width: 76, height: 68)
            .background(Color.mugshotMint.opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("Your criteria see it this way")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.espressoBrown)
                Text(scoresDiffer ? "Your \(currentScore, specifier: "%.1f") gut score still stays in charge." : "Your score and criteria are aligned.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if scoresDiffer {
                Button("Use \(suggestedScore, specifier: "%.1f")", action: onUse)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.foamWhite)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color.mugshotSage)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                    .accessibilityHint("Uses the exact one-decimal criteria suggestion")
            }
        }
        .padding(13)
        .background(Color.sandBeige.opacity(0.46))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous)
                .stroke(Color.mugshotMint.opacity(0.58), lineWidth: 1)
        )
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
