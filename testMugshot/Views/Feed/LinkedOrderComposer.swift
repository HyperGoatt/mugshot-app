import SwiftUI

enum LinkedOrderEligibility {
    static func isShareable(_ row: SupabaseVisitRow) -> Bool {
        row.journalContext == .cafe && row.cafeId != nil && row.isCafeSessionPrimary &&
        row.uploadState == VisitUploadState.complete.rawValue && row.visibility.lowercased() == "friends"
    }

    static func candidate(_ row: SupabaseVisitRow, for source: SupabaseVisitRow, viewerID: UUID, grouped: Bool) -> Bool {
        isShareable(source) && source.userId != viewerID && isShareable(row) &&
        row.userId == viewerID && row.cafeId == source.cafeId && row.id != source.id && !grouped
    }
}

struct LinkedOrderContext: View {
    @Binding var draft: SipDraft
    let locked: Bool

    var body: some View {
        if let intent = draft.linkedOrderIntent, intent.matches(draft, viewerID: draft.ownerUserID),
           case let .join(_, _, name) = intent.action, let cafe = draft.cafe {
            HStack {
                Label("With \(name) at \(cafe.consumerDisplayName)", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("linkedOrders.context")
                Spacer(minLength: 2)
                Button {
                    draft.linkedOrderIntent = nil
                } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .disabled(locked)
                .accessibilityLabel("Continue without linking your order")
            }
            .foregroundStyle(Color.mugshotSageText)
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .background(Color.creamWhite)
        }
    }
}

struct LinkedOrderReview: View {
    @Binding var draft: SipDraft
    @ObservedObject private var store = LinkedOrderStore.shared
    @State private var choosing = false

    private var selected: [UUID] {
        if case let .invite(ids) = draft.linkedOrderIntent?.action { return ids }
        return []
    }

    var body: some View {
        if draft.context == .cafe, draft.visibility != .private,
           let ownerID = draft.ownerUserID, let cafe = draft.cafe, store.isAvailable(for: ownerID) {
            Divider()
            Toggle(isOn: $draft.shareCafeRating) {
                Text("Include cafe rating and criteria").font(.subheadline.weight(.semibold))
            }
            .tint(.mugshotSageText)
            .frame(minHeight: 48)
            .accessibilityIdentifier("linkedOrders.includeCafe")
            if draft.visibility == .friends, draft.cafeSessionSipRole != .secondary {
                if case .join = draft.linkedOrderIntent?.action {
                    Text("Posting links your order. Only friends who can see both orders see the connection.")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                } else {
                    Divider()
                    Button {
                        choosing = true
                    } label: {
                        HStack {
                            Label(selected.isEmpty ? "Link orders with friends" :
                                    selected.count == 1 ? "Invite 1 friend" : "Invite \(selected.count) friends",
                                  systemImage: "link")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 48)
                    }
                    .accessibilityIdentifier("linkedOrders.inviteOnPost")
                    .sheet(isPresented: $choosing) {
                        LinkedOrderPicker(viewerID: ownerID, cafeName: cafe.consumerDisplayName, selection: selected) { ids, _ in
                            draft.linkedOrderIntent = ids.isEmpty ? nil :
                                LinkedOrderIntent(draft: draft, ownerID: ownerID, action: .invite(ids))
                        }
                    }
                }
            }
        }
    }
}
