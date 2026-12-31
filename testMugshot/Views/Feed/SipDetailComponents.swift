import SwiftUI

struct SipDetailByline: View {
    let model: SipDetailContentModel
    let onAuthorTap: (() -> Void)?

    var body: some View {
        if let onAuthorTap {
            Button(action: onAuthorTap) { byline }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the author’s profile")
        } else {
            byline
        }
    }

    private var byline: some View {
        HStack(spacing: 9) {
            MugshotAvatar(name: model.authorName, size: 37, imageURL: model.authorAvatarURL)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.authorName)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                HStack(spacing: 3) {
                    if let location = model.locationSubtitle?.remoteTrimmedNonEmpty {
                        Text(location).minimumScaleFactor(0.85).allowsTightening(true).truncationMode(.tail)
                        Text("·")
                    }
                    Text(shortDate).layoutPriority(1)
                    Text("·")
                    Image(systemName: SipAudience(model.visibility).icon)
                        .font(.caption2.weight(.medium))
                        .layoutPriority(1)
                }
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
            }
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([model.authorName, model.locationSubtitle, model.timestamp, SipAudience(model.visibility).title]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var shortDate: String {
        let date = model.sharePayload.date
        if Calendar.current.isDateInToday(date) {
            return model.sharePayload.isOwner ? "Today" : SipDetailFormat.relative(date)
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct SipDetailMenu<Extra: View>: View {
    let presentation: SipDetailPresentation
    let onAction: (SipDetailAction) -> Void
    var inline = false
    @ViewBuilder var extra: () -> Extra
    @State private var isPreparingShare = false

    var body: some View {
        let capabilities = presentation.capabilities
        Menu {
            extra()
            ForEach(capabilities.menuActions) { action in
                Button(role: action == .delete ? .destructive : nil) {
                    if action == .share {
                        isPreparingShare = true
                    } else {
                        onAction(action)
                    }
                } label: {
                    Label(action == .share ? "Share sip" : action.title, systemImage: action.systemImage)
                }
            }
        } label: {
            let symbol = Image(systemName: isPreparingShare ? "hourglass" : "ellipsis")
                .font(.system(size: 17, weight: .bold))
            if inline {
                symbol.foregroundStyle(Color.roastBrown)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            } else {
                symbol.sipDetailToolbarIcon()
            }
        }
        .menuStyle(.button)
        .disabled(isPreparingShare)
        .accessibilityLabel("Sip actions")
        .modifier(SipSharePresenter(payload: presentation.content.sharePayload, isPreparing: $isPreparingShare))
    }
}

enum SipAudience: Equatable {
    case owner, friends, everyone

    init(_ label: String?) {
        switch label?.lowercased() {
        case "friends": self = .friends
        case "everyone", "public": self = .everyone
        default: self = .owner
        }
    }

    var icon: String {
        switch self {
        case .owner: "lock.fill"
        case .friends: "person.2.fill"
        case .everyone: "globe"
        }
    }

    var title: String {
        switch self {
        case .owner: "Only you"
        case .friends: "Friends"
        case .everyone: "Public"
        }
    }
}

struct SipDetailSummary: View {
    let model: SipDetailContentModel
    @Binding var photoIndex: Int
    let onCafeTap: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var drinkSize: CGFloat = 29
    @ScaledMetric(relativeTo: .body) private var captionSize: CGFloat = 15.5

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(model.drinkName)
                    .font(.system(size: drinkSize, design: .serif))
                    .tracking(-0.48)
                    .fixedSize(horizontal: false, vertical: true)
                if model.sipScore > 0 {
                    inlineRating(model.sipScore, label: "Sip", large: true)
                }
                Spacer(minLength: 0)
                if model.photos.count > 1 { pageControl }
            }
            if let onCafeTap {
                Button(action: onCafeTap) {
                    location
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sip.detail.cafe")
                .accessibilityLabel(model.locationName)
                .accessibilityValue(cafeAccessibilityValue)
                .accessibilityHint("Opens the cafe")
                .padding(.vertical, -9)
            } else {
                location
            }
            if let caption = model.caption {
                Text(caption)
                    .font(.system(size: captionSize))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .foregroundStyle(Color.espressoBrown)
        .padding(.horizontal, 18)
        .padding(.top, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cafeAccessibilityValue: String {
        var parts: [String] = []
        if let score = model.contextScore, score > 0 {
            parts.append("Cafe \(score.formatted(.number.precision(.fractionLength(1)))) out of five")
        }
        if let locality = model.locationSubtitle?.remoteTrimmedNonEmpty, locality != model.locationName {
            parts.append(locality)
        }
        return parts.joined(separator: ", ")
    }

    private var location: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(model.locationName)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let score = model.contextScore, score > 0 {
                inlineRating(score, label: model.contextRatingLabel ?? "Setting", large: false)
            }
            if onCafeTap != nil {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.roastBrown)
        .multilineTextAlignment(.leading)
    }

    private func inlineRating(_ score: Double, label: String, large: Bool) -> some View {
        Text(score, format: .number.precision(.fractionLength(1)))
            .font(large ? .title2.weight(.semibold) : .callout.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.mugshotSageText)
            .fixedSize()
            .padding(.leading, large ? 11 : 9)
            .overlay(alignment: .leading) {
                Capsule().fill(Color.mugshotSage.opacity(0.88))
                    .frame(width: 1.4, height: large ? 21 : 14)
            }
            .accessibilityLabel("\(label) \(score.formatted(.number.precision(.fractionLength(1)))) out of five")
    }

    private var pageControl: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                photoIndex = (photoIndex + 1) % model.photos.count
            }
        } label: {
            HStack(spacing: 4) {
                ForEach(model.photos.indices, id: \.self) { index in
                    Capsule().fill(index == photoIndex ? Color.mugshotSageText : Color.mugshotLine)
                        .frame(width: index == photoIndex ? 13 : 6, height: 6)
                }
            }
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -5)
        .alignmentGuide(.firstTextBaseline) { $0.height / 2 + 8 }
        .accessibilityLabel("Photo \(photoIndex + 1) of \(model.photos.count)")
        .accessibilityHint("Shows the next photo")
    }
}

struct SipDetailJournal: View {
    let sections: [SipJournalNoteSection]
    let title: String
    let audience: SipAudience
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var noteSize: CGFloat = 16.5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Button(action: toggle) {
                let heading = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 8))
                heading {
                    HStack(spacing: 9) {
                        Image(systemName: "book")
                            .font(.title3)
                            .foregroundStyle(Color.mugshotSageText)
                        Text(title).font(.system(.title2, design: .serif))
                            .tracking(-0.6)
                    }
                    HStack(spacing: 6) {
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        Image(systemName: audience.icon)
                        Text(audience.title)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .padding(.leading, 5)
                    }
                    .foregroundStyle(Color.roastBrown)
                    .font(.footnote.weight(.medium))
                }
                .multilineTextAlignment(.leading)
                .padding(.top, 11)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sip.detail.journal.toggle")
            .accessibilityLabel("\(title), \(audience.title)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                VStack(alignment: .leading, spacing: 19) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(section.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.mugshotSageText)
                                .accessibilityAddTraits(.isHeader)
                            Text(section.text)
                                .font(.system(size: noteSize, design: .serif))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        .padding(.leading, 15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.mugshotMint).frame(width: 2.5)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 13)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle)
                .transition(.opacity)
            }
        }
        .foregroundStyle(Color.espressoBrown)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            expanded.toggle()
        }
    }
}

struct MugshotScoreStamp: View {
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            Circle().fill(Color.foamWhite.opacity(0.93))
            Circle().strokeBorder(Color.mugshotSageText.opacity(0.70), lineWidth: 1.1)
            Circle()
                .strokeBorder(Color.mugshotSageText.opacity(0.68),
                              style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1.2, 2.4]))
                .padding(size * 0.06)
            Image(MugsyCatalogPose.tasteExplorer.assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.96, height: size * 0.96)
                .offset(x: -size * 0.03, y: -size * 0.096)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-6))
        .accessibilityHidden(true)
    }
}

extension View {
    func sipDetailToolbarIcon() -> some View {
        foregroundStyle(Color.espressoBrown)
            .frame(width: 38, height: 38)
            .background(Color.foamWhite.opacity(0.94), in: Circle())
            .overlay(Circle().strokeBorder(Color.espressoBrown.opacity(0.08), lineWidth: 0.66))
            .shadow(color: Color.espressoBrown.opacity(0.05), radius: 1.7, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

extension SipDetailContentModel {
    func journalHeading(isOwner: Bool) -> String {
        guard !isOwner else { return "Your journal" }
        let first = authorName.split(whereSeparator: \.isWhitespace).first.map(String.init)
        return first.map { "\($0)’s journal" } ?? "Journal"
    }

    func journalSections(isOwner: Bool) -> [SipJournalNoteSection] {
        if isOwner, let privateNote = privateNote?.remoteTrimmedNonEmpty {
            return [SipJournalNoteSection(title: "Sip", text: privateNote)]
        }
        guard isOwner || SipAudience(journalVisibility) != .owner else { return [] }
        if !sharedRawNoteSections.isEmpty { return sharedRawNoteSections }
        guard let raw = sharedRawNote?.remoteTrimmedNonEmpty else { return [] }
        return [SipJournalNoteSection(title: "Sip", text: raw)]
    }
}
