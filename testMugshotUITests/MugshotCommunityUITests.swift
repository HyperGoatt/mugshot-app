import XCTest

/// Synthetic people and profiles. Do not change a relationship, open Contacts or send a message.
@MainActor
final class MugshotCommunityUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func open(_ route: String, large: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-reduce-motion",
            "--ui-testing-\(route)-design-qa"
        ]
        app.launchArguments += extra
        if large { app.launchArguments.append("--ui-testing-accessibility-xxxl") }
        app.launch()
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + "-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    private func reveal(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<14 {
            if item.exists && item.isHittable { return }
            if item.exists && item.frame.maxY < app.frame.midY {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
        }
        XCTAssertTrue(item.isHittable)
    }

    private func checkPeople(large: Bool) {
        let app = open("people-hub", large: large)
        let decline = app.buttons["Decline"].firstMatch
        let accept = app.buttons["Accept"].firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 10))
        let suffix = large ? "-large" : ""
        capture("people" + suffix, in: app)
        reveal(decline, in: app)
        let targets = [accept.frame.height, decline.frame.height]
        let invitation = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Invite contacts"
        )).firstMatch
        reveal(invitation, in: app)
        invitation.tap()
        let cancel = app.buttons["Not now"].firstMatch
        let choose = app.buttons["Choose a contact"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        capture("contact-education" + suffix, in: app)
        reveal(cancel, in: app)
        capture("contact-cancel" + suffix, in: app)
        let cancellationHeight = cancel.frame.height
        XCTAssertTrue(choose.exists)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        let qr = app.buttons["My QR"].firstMatch
        reveal(qr, in: app)
        qr.tap()
        let done = app.navigationBars["My QR"].buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        capture("profile-qr" + suffix, in: app)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        let hide = app.buttons["Hide suggestion for Elena Park"]
        reveal(hide, in: app)
        capture("suggestion" + suffix, in: app)
        XCTAssertTrue(accept.exists)
        for height in targets + [cancellationHeight, hide.frame.height, hide.frame.width] {
            XCTAssertGreaterThanOrEqual(height + 0.001, 44)
        }
    }

    func testPeopleAndPrivateInviteCancellation() {
        checkPeople(large: false)
    }

    func testPeopleAndPrivateInviteAtAccessibilitySize() {
        checkPeople(large: true)
    }

    func testFriendRequestCannotBeAnsweredTwiceWhileWaiting() {
        let app = open("people-hub", extra: ["--people-state=pending"])
        let accept = app.buttons["Accept"]
        let decline = app.buttons["Decline"]
        XCTAssertTrue(accept.waitForExistence(timeout: 6))
        XCTAssertFalse(accept.isEnabled)
        XCTAssertFalse(decline.isEnabled)
        XCTAssertTrue(app.buttons["My QR"].isEnabled)
        capture("people-request-waiting", in: app)
    }

    func testPeopleFailureKeepsInvitationAndSearchAvailable() {
        let app = open("people-hub", extra: ["--people-state=unavailable"])
        let status = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "People couldn’t load"
        )).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["My QR"].exists)
        capture("people-unavailable", in: app)
    }

    func testInvitationScrollWithMotionEnabled() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing", "--ui-testing-reset", "--ui-testing-people-hub-design-qa",
            "--people-state=unavailable", "--ui-testing-accessibility-xxxl"
        ]
        app.launch()
        let invite = app.buttons["Create invite link"].firstMatch
        XCTAssertTrue(invite.waitForExistence(timeout: 7))
        let mugsy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mugsy,")).firstMatch
        try XCTSkipUnless(mugsy.exists && mugsy.isHittable && !invite.isHittable,
                          "Requires the large-text viewport with Mugsy visible above the fold")
        let y = invite.frame.minY
        mugsy.swipeUp(velocity: .slow)
        capture("invite-mugsy-swipe", in: app)
        XCTAssertLessThan(invite.frame.minY, y - 10)
    }

    func testInvitationFailureRetainsRetryAndCanClose() {
        for state in ["unavailable", "contact-error"] {
            let app = open("people-hub", large: true, extra: ["--people-state=\(state)"])
            if state == "unavailable" {
                let invite = app.buttons["Create invite link"].firstMatch
                XCTAssertTrue(invite.waitForExistence(timeout: 7))
                capture("invite-initial", in: app)
                if !invite.isHittable {
                    let initialY = invite.frame.minY
                    app.swipeUp(velocity: .slow)
                    capture("invite-scrolled", in: app)
                    XCTAssertLessThan(invite.frame.minY, initialY - 10)
                }
                reveal(invite, in: app)
                invite.tap()
            }
            let retry = app.buttons["Retry"].firstMatch
            XCTAssertTrue(retry.waitForExistence(timeout: 6))
            reveal(retry, in: app)
            XCTAssertGreaterThanOrEqual(retry.frame.height + 0.001, 44)
            capture("invitation-\(state)", in: app)
            retry.tap()
            XCTAssertTrue(retry.waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["Open Messages"].exists)
            XCTAssertFalse(app.buttons["Choose someone to invite"].exists)
            app.navigationBars[state == "unavailable" ? "Invite" : "Private invitation"].buttons["Done"].tap()
            XCTAssertTrue(retry.waitForNonExistence(timeout: 4))
        }
    }
}
