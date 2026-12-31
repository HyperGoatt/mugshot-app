import Foundation

/// An invitation references its own draft. No rating, caption or note crosses between people.
struct LinkedOrderIntent: Codable, Equatable {
    enum Action: Codable, Equatable {
        case join(invitationID: UUID, sourceID: UUID, firstName: String)
        case invite([UUID])
    }

    let ownerID: UUID
    let draftID: UUID
    let cafeID: UUID
    let remoteCafeID: UUID?
    let action: Action

    init?(draft: SipDraft, ownerID: UUID, action: Action) {
        guard let cafe = draft.cafe, draft.context == .cafe, draft.visibility == .friends,
              draft.cafeSessionSipRole != .secondary, draft.ownerUserID == ownerID else { return nil }
        switch action {
        case .join:
            guard cafe.remoteCafeId != nil else { return nil }
        case let .invite(ids):
            guard (1...100).contains(Set(ids).count), !ids.contains(ownerID) else { return nil }
        }
        self.draftID = draft.id
        self.ownerID = ownerID
        self.cafeID = cafe.id
        self.remoteCafeID = cafe.remoteCafeId
        self.action = action
    }

    func matches(_ draft: SipDraft, viewerID: UUID?) -> Bool {
        guard ownerID == viewerID, ownerID == draft.ownerUserID,
              draftID == draft.id, draft.context == .cafe, draft.visibility == .friends,
              draft.cafeSessionSipRole != .secondary,
              let cafe = draft.cafe else { return false }
        if let remoteCafeID { return remoteCafeID == cafe.remoteCafeId }
        return cafe.id == cafeID
    }

    /// The same ownership and location constraints apply to foreground and recovered uploads.
    func canCommit(_ submission: PendingVisitSubmissionRecord) -> Bool {
        guard submission.isRemoteFinalized, !submission.needsCafeSessionPublicationCompletion,
              submission.needsLinkedOrderCompletion, submission.linkedOrderIntent == self,
              ownerID == submission.userId, draftID == submission.id,
              submission.resolvedEntryContext == .cafe, submission.visibility == .friends,
              submission.cafeSession?.sipRole != .secondary, let cafe = submission.cafe else { return false }
        if let remoteCafeID { return remoteCafeID == cafe.remoteCafeId }
        return cafe.id == cafeID
    }

    func accepts(_ invitation: LinkedOrderInvitation, now: Date) -> Bool {
        guard case let .join(id, source, _) = action else { return false }
        return invitation.id == id && invitation.sourceVisitID == source &&
            invitation.recipientID == ownerID && invitation.expiresAt > now
    }
}

/// Unavailable is terminal. An expired or withdrawn invite can never hold a saved sip in the outbox.
enum LinkedOrderReceipt: String, Codable {
    case linked, invited, unavailable

    var message: String {
        switch self {
        case .linked: "Your order is linked."
        case .invited: "Invitations sent."
        case .unavailable: "Your sip is posted separately. This link is no longer available."
        }
    }
}
