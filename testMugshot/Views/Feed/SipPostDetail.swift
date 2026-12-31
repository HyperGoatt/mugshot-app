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
    let responses: [SipSensoryResponseSnapshot]

    var id: SipDetailJournalSide { side }

    init?(
        side: SipDetailJournalSide, label: String, subject: String,
        score: Double?, note: String?, ratings: [SipDetailRatingItem],
        responses: [SipSensoryResponseSnapshot] = []
    ) {
        self.side = side
        self.label = label
        self.subject = subject
        self.score = score.flatMap { (0.5...5).contains($0) ? $0 : nil }
        self.note = note?.remoteTrimmedNonEmpty
        self.ratings = self.score == nil ? [] : ratings
        self.responses = responses.filter { $0.state != .notAsked && $0.state != .skipped }
        guard self.note != nil || !self.ratings.isEmpty || !self.responses.isEmpty else { return nil }
    }
}

/// Both personal and social routes use the same post. Only an owner's
/// personal reading may include unshared notes, scores and tasting responses.
struct SipPostReading {
    let contextScore: Double?
    let contextScoreIsPrivate: Bool
    let noteAudience: SipAudience
    let entries: [SipPostJournalEntry]
}

extension SipDetailPresentation {
    var postAuthor: String {
        capabilities.isOwner ? "Your" : content.authorName.split(whereSeparator: \.isWhitespace)
            .first.map { "\($0)’s" } ?? "Shared"
    }

    func postReading(fromFeed: Bool) -> SipPostReading {
        let personal = capabilities.isOwner && !fromFeed
        let notes = content.journalSections(isOwner: personal)
        let contextScore = personal ? content.contextScore : content.sharePayload.contextRating
        let privatePost = SipAudience(content.visibility) == .owner
        let noteAudience: SipAudience = privatePost || content.privateNote != nil
            ? .owner : SipAudience(content.journalVisibility)
        var entries = [SipPostJournalEntry]()
        if let sip = SipPostJournalEntry(
            side: .sip, label: "Sip", subject: content.drinkName, score: content.sipScore,
            note: notes.first { $0.title == "Sip" }?.text, ratings: content.ratings,
            responses: personal ? content.sensorySnapshot?.responses ?? [] : []
        ) {
            entries.append(sip)
        }
        if let label = content.contextRatingLabel ?? notes.first(where: { $0.title == "Setting" })?.title,
           let place = SipPostJournalEntry(
               side: .cafe, label: label, subject: content.locationName, score: contextScore,
               note: notes.first { $0.title == label }?.text, ratings: content.contextRatings
           ) {
            entries.append(place)
        }
        return SipPostReading(
            contextScore: contextScore,
            contextScoreIsPrivate: personal && contextScore != nil && content.sharePayload.contextRating == nil,
            noteAudience: noteAudience,
            entries: entries
        )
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
                SipDetailMenu(presentation: presentation, onAction: onAction) {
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
    let reading: SipPostReading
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
                if let label = model.contextRatingLabel, let value = reading.contextScore {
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
            let hasEntry = reading.entries.contains { $0.side == side }
            let isPrivate = side == .cafe && reading.contextScoreIsPrivate
            let number = value.formatted(.number.precision(.fractionLength(1)))
            let badge = HStack(spacing: 5) {
                if isPrivate { Image(systemName: "lock.fill").font(.caption2) }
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
            .accessibilityLabel("\(label) \(number) out of five" + (isPrivate ? ", Only you" : ""))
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
    let reading: SipPostReading
    let author: String
    private var entries: [SipPostJournalEntry] { reading.entries }
    private var audience: SipAudience { reading.noteAudience }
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
                        if entry.side == .cafe && reading.contextScoreIsPrivate {
                            Image(systemName: "lock.fill").font(.caption2).accessibilityLabel("Rating only visible to you")
                        }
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
            if !entry.responses.isEmpty {
                Label("Tasting notes · Only you", systemImage: "lock.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.roastBrown)
                    .padding(.bottom, 8)
                ForEach(entry.responses) { response in
                    SipSensoryResponseDetail(response: response)
                        .padding(.bottom, 10)
                }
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
