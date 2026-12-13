import Foundation
import Testing
@testable import testMugshot

struct JournalBookmarkDisplayTests {
    @Test func pendingAdditionIsNotConfirmedTwice() {
        let sip = UUID()
        var view = JournalBookmarkDisplay(confirmed: [])
        #expect(view.begin(sip) == true)
        #expect(view.confirmed.isEmpty)
        #expect(view.begin(sip) == nil)
        view.finish(sip, succeeded: true)
        view.finish(sip, succeeded: true)
        #expect(view.confirmed == [sip])
        #expect(view.pending.isEmpty)
    }

    @Test func removalRemainsVisibleOnFailureAndCanBeRetried() {
        let sip = UUID()
        var view = JournalBookmarkDisplay(confirmed: [sip])
        #expect(view.begin(sip) == false)
        #expect(view.confirmed == [sip])
        #expect(view.begin(sip) == nil)
        view.finish(sip, succeeded: false)
        #expect(view.failed == [sip])
        #expect(view.confirmed == [sip])
        #expect(view.begin(sip) == false)
        #expect(view.failed.isEmpty)
        view.finish(sip, succeeded: true)
        #expect(view.confirmed.isEmpty)
    }

    @Test func concurrentResultsAffectOnlyTheirOwnRowsAndPresentation() {
        let first = UUID(), second = UUID()
        var owner = JournalBookmarkDisplay(confirmed: [second])
        let reopened = JournalBookmarkDisplay(confirmed: [])
        #expect(owner.begin(first) == true)
        #expect(owner.begin(second) == false)
        owner.finish(second, succeeded: true)
        #expect(owner.pending == [first])
        owner.finish(first, succeeded: false)
        #expect(owner.confirmed.isEmpty)
        #expect(owner.failed == [first])
        #expect(reopened.confirmed.isEmpty && reopened.pending.isEmpty && reopened.failed.isEmpty)
    }
}
