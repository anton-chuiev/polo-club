import XCTest

/// Smoke flow through the member app: OTP sign-in → POPIA consent → every Home tab → sign-out.
/// XCUITest has no Swift Testing support, so this target stays on XCTest.
final class PoloMemberUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMemberSignsInConsentsSeesPassAndSignsOut() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()

        signIn(app, phone: "820000001", code: "123456")

        // Only the required purpose: `clubUpdates` would raise the notification permission alert.
        let accessControl = app.switches["consent.accessControl"]
        XCTAssertTrue(accessControl.waitForExistence(timeout: timeout))
        turnOn(accessControl)
        app.buttons["consent.agree"].tap()

        XCTAssertTrue(app.images["pass.qr"].waitForExistence(timeout: timeout))

        for tab in ["Schedule", "Updates", "Guests"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: timeout), "\(tab) tab didn't open")
        }
        app.tabBars.buttons["Pass"].tap()

        app.buttons["more.menu"].firstMatch.tap()
        app.buttons["more.signOut"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Sign out' AND identifier != 'more.signOut'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        XCTAssertTrue(app.textFields["signIn.phone"].waitForExistence(timeout: timeout))
    }

    private func signIn(_ app: XCUIApplication, phone: String, code: String) {
        let phoneField = app.textFields["signIn.phone"]
        XCTAssertTrue(phoneField.waitForExistence(timeout: timeout))
        phoneField.tap()
        phoneField.typeText(phone)
        app.buttons["signIn.sendCode"].tap()

        let codeField = app.textFields["signIn.code"]
        XCTAssertTrue(codeField.waitForExistence(timeout: timeout))
        codeField.tap()
        codeField.typeText(code)
        app.buttons["signIn.verify"].tap()
    }

    /// A SwiftUI `Toggle` with a label exposes the whole row as the switch, and a tap on its center lands on the label;
    /// the inner switch is the control itself.
    private func turnOn(_ toggle: XCUIElement) {
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        control.tap()
        XCTAssertEqual(toggle.value as? String, "1")
    }
}
