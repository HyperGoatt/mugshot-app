//
//  testMugshotUITestsLaunchTests.swift
//  testMugshotUITests
//
//  Created by Joseph Rosso on 11/14/25.
//

import XCTest

final class testMugshotUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunch() throws {
        let app = XCUIApplication()
        app.launch()

        // Capture the complete display. The app-only screenshot can use
        // portrait bounds while launching in landscape on iPad.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
