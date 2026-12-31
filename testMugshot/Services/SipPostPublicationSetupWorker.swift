import Foundation
import Supabase

struct SipPostPublicationSetupPlan: Equatable {
    let visitID: UUID
    let cafeSession: PendingCafeSessionLink?
    let v3Reflection: V3VisitReflection?
    let recipePublication: SipRecipePublicationContract?
    let taggedUserIDs: [UUID]?

    static func make(
        from submission: PendingVisitSubmissionRecord
    ) -> SipPostPublicationSetupPlan? {
        guard submission.isRemoteFinalized else { return nil }
        return SipPostPublicationSetupPlan(
            visitID: submission.id,
            cafeSession: submission.needsCafeSessionPublicationCompletion
                ? submission.cafeSession
                : nil,
            v3Reflection: submission.needsV3ReflectionCompletion
                ? submission.v3Reflection
                : nil,
            recipePublication: submission.needsRecipePublicationCompletion
                ? submission.recipePublication
                : nil,
            taggedUserIDs: submission.needsVisitTagsCompletion
                ? submission.taggedCompanions?.map(\.userID)
                : nil
        )
    }
}

struct SipPostPublicationSetupResult {
    let submission: PendingVisitSubmissionRecord
    let warning: String?

    var completionMessage: String? {
        warning ?? submission.linkedOrderReceipt?.message
    }
}

/// Completes projections that deliberately sit beyond the canonical visit
/// commit. Automatic outbox recovery uses the composer's frozen setup plan
/// and monotonic receipts so it cannot infer a different audience or repeat
/// completed actions.
struct SipPostPublicationSetupWorker {
    let client: SupabaseClient
    var pendingStore: PendingVisitSubmissionStore = .shared

    func finish(
        submission: PendingVisitSubmissionRecord
    ) async -> SipPostPublicationSetupResult {
        guard let plan = SipPostPublicationSetupPlan.make(from: submission) else {
            return SipPostPublicationSetupResult(
                submission: submission,
                warning: nil
            )
        }
        let social = SocialDiscoveryService(client: client)
        let cafeSessions = CafeSessionService(client: client)
        var updatedSubmission = submission
        var failedActions: [String] = []
        var canonicalAudienceReady = true

        if let session = plan.cafeSession {
            do {
                switch session.sipRole {
                case .primary:
                    try await cafeSessions.publishSession(
                        sessionID: session.sessionID,
                        visibility: submission.visibility,
                        snapshot: session.experienceSnapshot,
                        sharing: session.shareProjection
                    )
                case .secondary:
                    try await cafeSessions.appendSip(
                        sessionID: session.sessionID,
                        visitID: submission.id,
                        order: session.sipOrder,
                        reorderIntention: session.reorderIntention
                    )
                }
                updatedSubmission = try saveReceipt(updatedSubmission) {
                    $0.cafeSessionPublicationCompletedAt = .now
                }
            } catch {
                canonicalAudienceReady = false
                failedActions.append("its cafe publication")
            }
        }

        // A cafe session visit remains private until its canonical session
        // audience is ready. Downstream projections remain retryable.
        guard canonicalAudienceReady else {
            return SipPostPublicationSetupResult(
                submission: updatedSubmission,
                warning: "This sip is already saved. Mugshot will retry the cafe visit setup without saving a second copy."
            )
        }

        if let reflection = plan.v3Reflection {
            do {
                _ = try await V3VisitReflectionService(client: client).upsert(reflection)
                updatedSubmission = try saveReceipt(updatedSubmission) {
                    $0.v3ReflectionCompletedAt = .now
                }
            } catch {
                failedActions.append("its reflection")
            }
        }

        if let recipePublication = plan.recipePublication {
            do {
                _ = try await social.configureRecipePublication(
                    for: plan.visitID,
                    contract: recipePublication
                )
                updatedSubmission = try saveReceipt(updatedSubmission) {
                    $0.recipePublicationCompletedAt = .now
                }
            } catch {
                failedActions.append("its recipe sharing")
            }
        }

        if let taggedUserIDs = plan.taggedUserIDs {
            do {
                try await social.setVisitTags(taggedUserIDs, for: plan.visitID)
                updatedSubmission = try saveReceipt(updatedSubmission) {
                    $0.visitTagsCompletedAt = .now
                }
            } catch {
                failedActions.append("its people tags")
            }
        }

        if submission.needsHomeRecipeAttachmentsCompletion {
            do {
                try await HomeRecipeWorkspaceService(client: client).attachRecipes(
                    submission.homeRecipeAttachments ?? [], visitID: submission.id, ownerID: submission.userId)
                updatedSubmission = try saveReceipt(updatedSubmission) { $0.homeRecipeAttachmentsCompletedAt = .now }
            } catch {
                failedActions.append("its recipe attachments")
            }
        }

        if updatedSubmission.needsLinkedOrderCompletion {
            do {
                let receipt = try await Self.finishLinkedOrder(updatedSubmission, using: .shared)
                updatedSubmission = try saveReceipt(updatedSubmission) { $0.linkedOrderReceipt = receipt }
            } catch let error as PostgrestError where error.code == "MS001" && failedActions.isEmpty {
                return SipPostPublicationSetupResult(
                    submission: updatedSubmission,
                    warning: "Your sip is saved. Mugshot will retry linking your order after the post is reviewed."
                )
            } catch {
                // A lost acknowledgement is retried with the original token or invite batch ID.
                // Never turn account switches, cancellations or network failures into a decline.
                failedActions.append("linking orders")
            }
        }

        let warning = failedActions.isEmpty
            ? nil
            : "This sip is already saved. Mugshot will retry \(failedActions.joined(separator: ", ")) without saving a second copy."
        return SipPostPublicationSetupResult(
            submission: updatedSubmission,
            warning: warning
        )
    }

    @MainActor
    static func finishLinkedOrder(
        _ submission: PendingVisitSubmissionRecord,
        using store: LinkedOrderStore
    ) async throws -> LinkedOrderReceipt {
        guard let intent = submission.linkedOrderIntent, intent.canCommit(submission) else { return .unavailable }
        try Task.checkCancellation()
        do {
            switch intent.action {
            case let .join(id, _, _):
                try await store.accept(invitationID: id, visitID: submission.id, viewerID: submission.userId)
                return .linked
            case let .invite(ids):
                try await store.invite(visitID: submission.id, recipientIDs: ids,
                                       viewerID: submission.userId, operationID: submission.id)
                return .invited
            }
        } catch let error as PostgrestError where error.code == "42501" || error.code == "22023" {
            return .unavailable
        }
    }

    private func saveReceipt(
        _ submission: PendingVisitSubmissionRecord,
        mutation: (inout PendingVisitSubmissionRecord) -> Void
    ) throws -> PendingVisitSubmissionRecord {
        var receipt = submission
        mutation(&receipt)
        try pendingStore.save(receipt)
        return pendingStore.load(
            visitId: receipt.id,
            userId: receipt.userId
        ) ?? receipt
    }
}
