import Foundation
import Testing
@testable import testMugshot

struct MugshotPullRefreshTests {
    @Test func aShortPullCancelsAndArmingRespondsOncePerGesture() {
        var state = MugshotPullRefreshState()
        state.interactionBegan()
        let shortPullArmed = state.updatePullDistance(40)
        let shortPullCycle = state.interactionEnded()
        #expect(!shortPullArmed)
        #expect(shortPullCycle == nil)
        state.updatePullDistance(0)
        #expect(state.phase == .idle)

        state.interactionBegan()
        let firstCrossing = state.updatePullDistance(112)
        let backingOff = state.updatePullDistance(24)
        let secondCrossing = state.updatePullDistance(140)
        #expect(firstCrossing)
        #expect(!backingOff)
        #expect(!secondCrossing)
        let cycle = state.interactionEnded()
        #expect(cycle != nil)
        #expect(state.phase == .refreshing)
        let duplicateCycle = state.beginRefresh()
        #expect(duplicateCycle == nil)
    }

    @Test func loadingReservationCompensatesForReboundWithoutCoveringContent() throws {
        var state = MugshotPullRefreshState()
        state.interactionBegan()
        state.updatePullDistance(112)
        let releasedCycle = state.interactionEnded()
        _ = try #require(releasedCycle)
        for pull: CGFloat in [112, 80, 40, 0] {
            state.updatePullDistance(pull)
            #expect(state.pullDistance + state.contentReservation >= MugshotPullRefreshState.indicatorHeight)
            #expect(state.visibleHeight() == MugshotPullRefreshState.indicatorHeight)
        }
        #expect(state.visibleHeight(scrollOffset: 48) == 64)
        #expect(state.visibleHeight(scrollOffset: 140) == 0)
    }

    @Test func onlySuccessfulCurrentCycleGetsACompletionPose() throws {
        var state = MugshotPullRefreshState()
        let oldCycle = state.beginRefresh()
        let old = try #require(oldCycle)
        state.cancel()
        let currentCycle = state.beginRefresh()
        let current = try #require(currentCycle)
        let acceptedOld = state.finish(cycle: old, succeeded: true)
        #expect(!acceptedOld)
        #expect(state.phase == .refreshing)
        let acceptedCurrent = state.finish(cycle: current, succeeded: true)
        #expect(acceptedCurrent)
        #expect(state.phase == .completed)
        #expect(state.progress == 1)
        state.endCompletion(cycle: old)
        #expect(state.phase == .completed)
        state.endCompletion(cycle: current)
        #expect(state.phase == .idle)
        #expect(state.visibleHeight() == 0)

        let failureCycle = state.beginRefresh()
        let failure = try #require(failureCycle)
        let acceptedFailure = state.finish(cycle: failure, succeeded: false)
        #expect(acceptedFailure)
        #expect(state.phase == .idle)
    }

    @Test func reducedMotionUsesDiscreteCoffeeStatesAndGeometryRejectsInvalidValues() {
        #expect(MugshotPullRefreshState.semanticProgress(0.10, reduceMotion: true) == 0)
        #expect(MugshotPullRefreshState.semanticProgress(0.33, reduceMotion: true) == 0.6)
        #expect(MugshotPullRefreshState.semanticProgress(0.72, reduceMotion: true) == 0.6)
        #expect(MugshotPullRefreshState.semanticProgress(0.91, reduceMotion: true) == 1)
        #expect(MugshotPullRefreshState.semanticProgress(0.33, reduceMotion: false) == 0.33)
        var state = MugshotPullRefreshState()
        state.interactionBegan()
        state.updatePullDistance(.infinity)
        #expect(state.progress == 0)
        state.updatePullDistance(-5)
        #expect(state.progress == 0)
    }

    @Test func backingBelowThresholdBeforeReleaseDoesNotRefresh() {
        var state = MugshotPullRefreshState()
        state.interactionBegan()
        state.updatePullDistance(140)
        state.updatePullDistance(60)
        let cycle = state.interactionEnded()
        #expect(cycle == nil)
        #expect(!state.isRefreshing)
        state.updatePullDistance(0)
        #expect(state.phase == .idle)
        #expect(state.visibleHeight() == 0)
    }

    @Test func partialPullNeverDrawsPastTheExposedSpaceAndCancelIgnoresLateGeometry() {
        var state = MugshotPullRefreshState()
        state.interactionBegan()
        for distance in stride(from: 0, through: 180, by: 5) {
            state.updatePullDistance(CGFloat(distance))
            #expect(state.visibleHeight() <= state.pullDistance + state.contentReservation)
            #expect(state.contentReservation == 0)
        }
        state.cancel()
        state.updatePullDistance(80)
        #expect(state.phase == .idle)
        #expect(state.visibleHeight() == 0)
    }
}
