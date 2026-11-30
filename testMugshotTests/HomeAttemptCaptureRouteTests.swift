import Foundation
import Testing
@testable import testMugshot

@MainActor
struct HomeAttemptCaptureRouteTests {
    @Test func freshRecipeLogCarriesItsExactSnapshotBeforeAutosave() throws {
        var attempt = HomeAttemptRecord(name: "Recipe-backed espresso")
        attempt.preparation = HomeRecipeContent(name: "Frozen preparation")
        attempt.preparation?.targets.dose = 18
        let scope = LocalAccountScope.user(UUID())
        let workspace = HomeRecipeWorkspace()
        let route = HomeAttemptCaptureRoute(attemptID: attempt.id, scope: scope, initialAttempt: attempt)

        #expect(route.resolvedAttempt(in: workspace, activeScope: scope) == attempt)
        #expect(workspace.attemptDrafts.isEmpty)
    }

    @Test func untouchedBlankLogDoesNotRequireAPersistedEnvelope() {
        let attempt = HomeAttemptRecord(name: "")
        let workspace = HomeRecipeWorkspace()
        let route = HomeAttemptCaptureRoute(attemptID: attempt.id, scope: .guest, initialAttempt: attempt)

        #expect(!attempt.hasMeaningfulDraftContent)
        #expect(route.resolvedAttempt(in: workspace, activeScope: .guest) == attempt)
        #expect(workspace.attemptDrafts.isEmpty)
    }

    @Test func durableDraftOverridesAnOlderRouteSnapshot() {
        let original = HomeAttemptRecord(name: "Before autosave")
        let scope = LocalAccountScope.user(UUID())
        let route = HomeAttemptCaptureRoute(attemptID: original.id, scope: scope, initialAttempt: original)
        var latest = original
        latest.name = "After autosave"
        latest.privateNote = "Current durable note"
        var workspace = HomeRecipeWorkspace()
        workspace.attemptDrafts = [latest]

        #expect(route.resolvedAttempt(in: workspace, activeScope: scope) == latest)
    }

    @Test func accountChangeRejectsBothDurableAndTransientCandidates() {
        let attempt = HomeAttemptRecord(name: "Account A make")
        let route = HomeAttemptCaptureRoute(
            attemptID: attempt.id, scope: .user(UUID()), initialAttempt: attempt
        )
        var workspace = HomeRecipeWorkspace()
        workspace.attemptDrafts = [attempt]
        #expect(route.resolvedAttempt(in: workspace, activeScope: .user(UUID())) == nil)
        #expect(route.resolvedAttempt(in: workspace, activeScope: .guest) == nil)
    }

    @Test func guestSnapshotCannotAppearAfterSignIn() {
        let attempt = HomeAttemptRecord(name: "Guest make")
        let route = HomeAttemptCaptureRoute(attemptID: attempt.id, scope: .guest, initialAttempt: attempt)
        #expect(route.resolvedAttempt(in: HomeRecipeWorkspace(), activeScope: .user(UUID())) == nil)
    }

    @Test func unrelatedSnapshotCannotFillAnAbsentDestination() {
        let attempt = HomeAttemptRecord(name: "Another make")
        let route = HomeAttemptCaptureRoute(attemptID: UUID(), scope: .guest, initialAttempt: attempt)
        #expect(route.resolvedAttempt(in: HomeRecipeWorkspace(), activeScope: .guest) == nil)
    }
}
