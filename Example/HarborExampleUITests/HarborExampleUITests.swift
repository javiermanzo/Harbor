//
//  HarborExampleUITests.swift
//  HarborExampleUITests
//
//  Created by Javier Manzo on 21/02/2023.
//

import XCTest

@MainActor
final class HarborExampleUITests: XCTestCase {

    override func setUpWithError() throws {
        // Stop immediately when a failure occurs.
        continueAfterFailure = false
    }

    func testLaunchShowsDemoScreen() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.navigationBars["Harbor Examples"].waitForExistence(timeout: 10))
        for product in ["Harbor", "HarborJRPC", "HarborWebSocket", "HarborImage"] {
            XCTAssertTrue(app.buttons[product].exists)
        }
        XCTAssertFalse(app.staticTexts["> Ready"].exists)
    }

    func testAreaOpensItsDemoSections() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.navigationBars["Harbor Examples"].waitForExistence(timeout: 10))
        app.buttons["Harbor"].tap()

        XCTAssertTrue(app.navigationBars["Harbor"].waitForExistence(timeout: 5))
        button(titled: "GET · Path", in: app).tap()
        XCTAssertTrue(app.staticTexts["> Ready"].waitForExistence(timeout: 5))
        XCTAssertTrue(button(titled: "GET - Simple Request", in: app).exists)
        XCTAssertTrue(app.staticTexts["> Ready"].exists)
    }

    func testProductDestinations() {
        let app = XCUIApplication()
        app.launch()
        for (product, action) in [("HarborJRPC", "Block Number"), ("HarborWebSocket", "Connect"), ("HarborImage", "Placeholders")] {
            app.buttons[product].tap()
            XCTAssertTrue(button(titled: action, in: app).waitForExistence(timeout: 5))
            app.navigationBars[product].buttons.firstMatch.tap()
        }
    }

    func testSettingsSheetOpensAndDismisses() throws {
        let app = XCUIApplication()
        app.launch()

        let navigationBar = app.navigationBars["Harbor Examples"]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 10))
        navigationBar.buttons.firstMatch.tap()

        let settings = app.navigationBars["Global Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.buttons["Done"].tap()
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 5))
    }

    /// The row labels also include the icon and chevron names, so match on a substring.
    private func button(titled title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }
}
