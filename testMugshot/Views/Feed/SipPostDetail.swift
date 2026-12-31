import SwiftUI

enum SipDetailJournalSide: String, Hashable, Sendable {
    case sip
    case cafe
}

/// A side is readable when it has authorized writing, saved criteria or both.
/// An overall star rating alone remains in the post summary.
struct SipPostJournalEntry: Identifiable, Equatable {
    let side: SipDetailJournalSide
    let label: String
    let subject: String
    let score: Double?
    let note: String?
    let ratings: [SipDetailRatingItem]

    var id: SipDetailJournalSide { side }

    init?(
        side: SipDetailJournalSide, label: String, subject: String,
        score: Double?, note: String?, ratings: [SipDetailRatingItem]
    ) {
        self.side = side
        self.label = label
        self.subject = subject
        self.score = score.flatMap { (0.5...5).contains($0) ? $0 : nil }
        self.note = note?.remoteTrimmedNonEmpty
        self.ratings = self.score == nil ? [] : ratings
        guard self.note != nil || !self.ratings.isEmpty else { return nil }
    }
}

extension SipDetailPresentation {
    func showsPost(fromFeed: Bool) -> Bool {
        !capabilities.isOwner || (fromFeed && SipAudience(content.visibility) != .owner)
    }

    var postAuthor: String {
        capabilities.isOwner ? "Your" : content.authorName.split(whereSeparator: \.isWhitespace)
            .first.map { "\($0)’s" } ?? "Shared"
    }

    var postJournal: [SipPostJournalEntry] {
        // Even when reading one's own social post, keep private writing in the owner Journal.
        let notes = content.journalSections(isOwner: false)
        var entries = [SipPostJournalEntry]()
        if let sip = SipPostJournalEntry(
            side: .sip, label: "Sip", subject: content.drinkName, score: content.sipScore,
            note: notes.first { $0.title == "Sip" }?.text, ratings: content.ratings
        ) {
            entries.append(sip)
        }
        if let label = content.contextRatingLabel ?? notes.first(where: { $0.title == "Setting" })?.title,
           let place = SipPostJournalEntry(
               side: .cafe, label: label, subject: content.locationName, score: content.sharePayload.contextRating,
               note: notes.first { $0.title == label }?.text, ratings: content.contextRatings
           ) {
            entries.append(place)
        }
        return entries
    }
}

struct SipPostToolbar: ToolbarContent {
    let presentation: SipDetailPresentation
    let mode: SipDetailPresentationMode
    let perform: (SipDetailAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preparingShare = false

    var body: some ToolbarContent {
        MugshotToolbarAction(placement: .topBarLeading) {
            Button { dismiss() } label: {
                Image(systemName: mode.dismissIcon)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(mode.dismissLabel)
        }
        ToolbarItem(placement: .principal) {
            Text("\(presentation.postAuthor) sip")
                .font(.system(.title3, design: .serif))
                .foregroundStyle(Color.espressoBrown)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
        if presentation.capabilities.menuActions.contains(.recommend) {
            MugshotToolbarAction(placement: .topBarTrailing) {
                Button { perform(.recommend) } label: {
                    Image(systemName: "paperplane").foregroundStyle(Color.espressoBrown)
                }
                .accessibilityLabel("Send to a friend")
            }
        } else if presentation.capabilities.menuActions.contains(.share) {
            MugshotToolbarAction(placement: .topBarTrailing) {
                Button { preparingShare = true } label: {
                    Image(systemName: preparingShare ? "hourglass" : "square.and.arrow.up")
                        .foregroundStyle(Color.espressoBrown)
                }
                .accessibilityLabel("Share sip")
                .disabled(preparingShare)
                .modifier(SipSharePresenter(payload: presentation.content.sharePayload, isPreparing: $preparingShare))
            }
        }
    }
}

struct SipPostProfileVisibility: View {
    let hidden: Bool
    let enabled: Bool
    let change: () -> Void

    var body: some View {
        Button(hidden ? "Show on my profile" : "Hide from my profile", action: change)
            .disabled(!enabled)
    }
}

@MainActor
struct SipPostLinks {
    let visit: RemoteVisitSummary
    let viewerID: UUID
    let dataManager: DataManager

    var header: some View {
        LinkedOrderButton(visit: visit, viewerID: viewerID, dataManager: dataManager, placement: .header)
    }

    var actions: some View {
        LinkedOrderButton(visit: visit, viewerID: viewerID, dataManager: dataManager, placement: .actions)
    }
}

struct SipPostByline: View {
    let presentation: SipDetailPresentation
    let links: SipPostLinks?
    let profileVisibility: SipPostProfileVisibility?
    let onAuthor: () -> Void
    let onAction: (SipDetailAction) -> Void
    let isWorking: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var model: SipDetailContentModel { presentation.content }

    private var author: some View {
        let audience = SipAudience(model.visibility)
        return HStack(spacing: 9) {
            MugshotAvatar(name: model.authorName, size: 42, imageURL: model.authorAvatarURL)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(presentation.capabilities.isOwner ? "You" : model.authorName)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                HStack(spacing: 4) {
                    Text(SipDetailFormat.relative(model.sharePayload.date))
                    Text("·")
                    Image(systemName: audience.icon).accessibilityHidden(true)
                    Text(audience == .everyone ? "Everyone" : audience.title)
                }
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if model.sharePayload.isRemote {
                    Button(action: onAuthor) { author }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the author’s profile")
                } else {
                    author
                }
                Spacer(minLength: 0)
                if textSize < .xxLarge { links?.header }
                SipDetailMenu(presentation: presentation, onAction: onAction, inline: true) {
                    profileVisibility
                }
                .disabled(isWorking)
            }
            if textSize >= .xxLarge { links?.header }
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
    }
}

struct SipPostSummary: View {
    let model: SipDetailContentModel
    let entries: [SipPostJournalEntry]
    let openCafe: (() -> Void)?
    let openEntry: (SipDetailJournalSide) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                Text(model.drinkName)
                    .font(.system(.title2, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                grade("Sip", value: model.sipScore, side: .sip)
            }
            layout {
                Group {
                    if let openCafe {
                        Button(action: openCafe) { location }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("sip.detail.cafe")
                            .accessibilityLabel(model.locationName)
                            .accessibilityHint("Opens the cafe")
                    } else { location }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let label = model.contextRatingLabel, let value = model.sharePayload.contextRating {
                    grade(label, value: value, side: .cafe)
                }
            }
            if let caption = model.caption {
                Text(caption).font(.body).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.espressoBrown)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var location: some View {
        HStack(spacing: 5) {
            Image(systemName: model.locationSystemImage)
            Text(model.locationName).fixedSize(horizontal: false, vertical: true)
            if openCafe != nil {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(openCafe == nil ? Color.roastBrown : .mugshotSageText)
        .multilineTextAlignment(.leading)
        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func grade(_ label: String, value: Double, side: SipDetailJournalSide) -> some View {
        if (0.5...5).contains(value) {
            let hasEntry = entries.contains { $0.side == side }
            let number = value.formatted(.number.precision(.fractionLength(1)))
            let badge = HStack(spacing: 5) {
                Text(label).font(.footnote.weight(.medium))
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(side == .sip ? Color.roastBrown : .mugshotSageText)
                Text(number).font(.callout.weight(.semibold)).monospacedDigit()
                if hasEntry { Image(systemName: "chevron.down").font(.caption2.weight(.medium)) }
            }
            .foregroundStyle(Color.roastBrown)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label) \(number) out of five")
            if hasEntry {
                Button { openEntry(side) } label: { badge }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the \(label.lowercased()) details")
                    .accessibilityIdentifier("sip.detail.jump.\(side.rawValue)")
            } else {
                badge
            }
        }
    }
}


struct SipPostJournal: View {
    let entries: [SipPostJournalEntry]
    let author: String
    let audience: SipAudience
    @Binding var expanded: Bool
    let focusedEntry: AccessibilityFocusState<SipDetailJournalSide?>.Binding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    private var hasWriting: Bool { entries.contains { $0.note != nil } }
    private var title: String { author + (hasWriting ? " journal" : " ratings") }
    private var hasArrows: Bool {
        entries.contains { $0.ratings.contains { $0.importance?.postArrow != nil } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Button(action: toggle) {
                let layout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    HStack(spacing: 8) {
                        Image(systemName: hasWriting ? "book" : "star")
                            .foregroundStyle(Color.mugshotSageText)
                        Text(title).font(.system(.title2, design: .serif))
                    }
                    HStack(spacing: 5) {
                        if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                        if hasWriting {
                            Image(systemName: audience.icon)
                            Text(audience.title)
                        }
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .padding(.leading, 3)
                    }
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.top, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sip.detail.journal.toggle")
            .accessibilityLabel(hasWriting ? "\(title), \(audience.title)" : title)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        if entry.id != entries.first?.id { Divider().padding(.bottom, 7) }
                        reflection(entry).id(entry.side)
                    }
                    if hasArrows { importanceKey }
                }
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

    private func reflection(_ entry: SipPostJournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(entry.label)
                    .font(.callout.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                Text("· \(entry.subject)")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let score = entry.score {
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.footnote)
                            .foregroundStyle(entry.side == .sip ? Color.roastBrown : .mugshotSageText)
                        Text(score, format: .number.precision(.fractionLength(1)))
                            .font(.body.weight(.semibold)).monospacedDigit()
                    }
                    .fixedSize()
                }
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused(focusedEntry, equals: entry.side)
            if let note = entry.note {
                Text(note)
                    .font(.system(.body, design: .serif))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.leading, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .leading) { Capsule().fill(Color.mugshotMint).frame(width: 2) }
                    .padding(.bottom, 12)
            }
            ForEach(Array(entry.ratings.enumerated()), id: \.offset) { _, row in
                SipPostCriterion(item: row)
            }
        }
        .padding(.bottom, 13)
    }

    private var importanceKey: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text("Importance").fontWeight(.medium)
                Spacer(minLength: 1)
                HStack(spacing: 11) { keyItems }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 6) {
                Text("Importance").fontWeight(.medium)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 120 : 82),
                                            alignment: .leading)], spacing: 8) { keyItems }
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.roastBrown)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 13)
        .accessibilityHidden(true)
    }

    private var keyItems: some View {
        ForEach([SipCriterionImportance.less, .normal, .more, .most]) { importance in
            HStack(spacing: 3) {
                if let arrow = importance.postArrow {
                    Image(systemName: arrow)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.mugshotSageText)
                }
                Text(importance.title)
            }
        }
    }
}

private struct SipPostCriterion: View {
    let item: SipDetailRatingItem
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var meterWidth: CGFloat = 112

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Text(item.name).fixedSize(horizontal: false, vertical: true)
                if let arrow = item.importance?.postArrow {
                    Image(systemName: arrow)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.mugshotSageText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if textSize < .xxLarge {
                GeometryReader { geometry in
                    Capsule().fill(Color.sandBeige)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.mugshotSage)
                                .frame(width: geometry.size.width * CGFloat(item.score / 5))
                        }
                }
                .frame(width: min(meterWidth, 120), height: 5)
            }
            Text(item.score, format: .number.precision(.fractionLength(1)))
                .fontWeight(.semibold)
                .monospacedDigit()
                .fixedSize()
        }
        .font(.subheadline)
        .foregroundStyle(Color.roastBrown)
        .frame(minHeight: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityValue([item.score.formatted(.number.precision(.fractionLength(1))) + " out of five",
                             item.importance.map { $0.title + " importance" }].compactMap { $0 }.joined(separator: ", "))
    }
}
