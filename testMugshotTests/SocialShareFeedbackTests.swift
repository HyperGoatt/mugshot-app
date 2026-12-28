#if DEBUG
import Testing
@testable import testMugshot

@MainActor
struct SocialShareFeedbackTests {
    @Test func aCompletedReadWaitsForTheWriteAndSurvivesOnlyAFailedSave() async {
        let original = SocialTicket(owner: "guest", source: "https://www.tiktok.com/t/Reading", findings: .init())
        for succeeded in [false, true] {
            var visible: SocialTicket?
            let write = Task { @MainActor in
                await Task.yield()
                if !succeeded { visible = original }
            }
            let deliver = await SocialReviewView.mayApplyRead(original, after: write) { visible }
            #expect(deliver == !succeeded)
            await write.value
        }
        let replacement = SocialTicket(owner: "guest", source: original.source, findings: .init())
        #expect(await !SocialReviewView.mayApplyRead(original, after: nil) { replacement })
        let switched = SocialTicket(owner: "other", source: original.source, findings: .init(), id: original.id)
        #expect(await !SocialReviewView.mayApplyRead(original, after: nil) { switched })
    }

    @Test func theShareHostSuppliesVisibilityWithoutAnAppScene() {
        #expect(SocialShareFeedback.isActive(host: true, scene: .background))
        #expect(!SocialShareFeedback.isActive(host: false, scene: .active))
        #expect(!SocialShareFeedback.isActive(host: nil, scene: .inactive))
        #expect(!SocialShareFeedback.isActive(host: nil, scene: .background))
        #expect(SocialShareFeedback.isActive(host: nil, scene: .active))
    }

    @Test func discoveryAndSavingHaveSeparateCues() {
        var feedback = SocialShareFeedback()
        #expect(feedback.discovery(hasResult: true) == nil)
        #expect(feedback.begin() == .softImpact)
        #expect(feedback.begin() == nil)
        #expect(feedback.discovery(hasResult: false) == nil)
        #expect(feedback.discovery(hasResult: true) == .mediumImpact)
        #expect(feedback.discovery(hasResult: true) == nil)
        #expect(SocialShareFeedback.accepted(.selection, current: false) == nil)
        #expect(SocialShareFeedback.accepted(.selection, current: true) == .success)
        for action in [SocialTicket.Action.whenReady, .review, .linkOnly] {
            #expect(SocialShareFeedback.accepted(action, current: true) == .softImpact)
        }
    }

    @Test func mugsyUsesTheRightPropWithoutMovingUnderReduceMotion() {
        #expect(SocialMugsy.Moment.reading(.opening).pose == .friendsHello)
        #expect(SocialMugsy.Moment.reading(.location).pose == .mapExplorer)
        #expect(SocialMugsy.Moment.reading(.video).pose == .cameraCompanion)
        #expect(SocialMugsy.Moment.reading(.scanning(done: 2, total: 6)).pose == .cameraCompanion)
        #expect(SocialMugsy.Moment.reading(.frames(done: 3, total: 12)).pose == .cameraCompanion)
        #expect(SocialMugsy.Moment.reading(.speech).pose == .cameraCompanion)
        #expect(SocialMugsy.Moment.reading(.photos(done: 1, total: 4)).pose == .cameraCompanion)
        for moment in [SocialMugsy.Moment.opening, .watching, .locating, .saved, .cafe, .recipe, .waiting, .review] {
            let still = SocialMugsy.Frame(moment, elapsed: 0.32, still: true)
            #expect(still.model == moment.pose.configuration)
            #expect(still.eyes == 1 && still.rise == 0 && still.glow == 0 && still.phase == 0)
        }
    }

    @Test func readingBlinksAndOnlyADiscoveryOrSaveGetsALanding() {
        let blink = SocialMugsy.Frame(.watching, elapsed: 0.75, still: false)
        #expect(blink.eyes < 0.01 && blink.rise == 0)
        let later = SocialMugsy.Frame(.watching, elapsed: 1.0, still: false)
        #expect(later.eyes == 1 && later.model.gaze != blink.model.gaze)
        for moment in [SocialMugsy.Moment.saved, .cafe, .recipe] {
            let up = SocialMugsy.Frame(moment, elapsed: 0.31, still: false)
            let landed = SocialMugsy.Frame(moment, elapsed: 0.56, still: false)
            let rest = SocialMugsy.Frame(moment, elapsed: 1.1, still: false)
            #expect(up.rise > 0.98 && landed.rise == 0 && rest.glow == 0)
            #expect(landed.model.legArticulation.bendProgress > rest.model.legArticulation.bendProgress)
            #expect(rest.model == moment.pose.configuration)
        }
        for moment in [SocialMugsy.Moment.waiting, .review] {
            #expect(SocialMugsy.Frame(moment, elapsed: 0.31, still: false).rise == 0)
        }
    }
}
#endif
