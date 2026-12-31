import SwiftUI

struct SipDetailMenu<Extra: View>: View {
    let presentation: SipDetailPresentation
    let onAction: (SipDetailAction) -> Void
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
            Image(systemName: isPreparingShare ? "hourglass" : "ellipsis")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.roastBrown)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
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
