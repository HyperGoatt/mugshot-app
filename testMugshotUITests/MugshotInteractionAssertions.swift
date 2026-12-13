import UIKit
import XCTest

extension XCTestCase {
    /// The keyboard can leave the caret visible while Done covers the
    /// bottom of the field. Include any border outside the native text area.
    @MainActor
    func assertFieldClearsKeyboard(
        _ field: XCUIElement, in app: XCUIApplication, inset: CGFloat = 0,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let done = app.buttons["mugshot.keyboard.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4), file: file, line: line)
        XCTAssertTrue(done.isHittable, file: file, line: line)
        XCTAssertLessThanOrEqual(field.frame.maxY + inset, done.frame.minY + 0.5, file: file, line: line)
    }

    @MainActor
    func focusInsideFieldEdge(
        _ field: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: -21)).tap()
        XCTAssertTrue(app.buttons["mugshot.keyboard.done"].firstMatch.waitForExistence(timeout: 3), file: file, line: line)
    }

    /// A center tap and the system hit-region audit both passed with
    /// the old toolbar, even though the button missed this interior tap.
    @MainActor
    func tapInsideToolbarEdge(
        _ action: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        // iOS 18 can return false for isHittable on an enabled Menu even
        // when the tap actually opens it. Each caller checks the outcome.
        XCTAssertTrue(action.exists, file: file, line: line)
        XCTAssertTrue(action.isEnabled, file: file, line: line)
        XCTAssertGreaterThanOrEqual(action.frame.width + 0.001, 44, file: file, line: line)
        XCTAssertGreaterThanOrEqual(action.frame.height + 0.001, 44, file: file, line: line)
        action.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: 0, dy: 21)).tap()
    }
}
