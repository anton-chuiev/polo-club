import XCTest

/// Smoke flow through `AppCoordinator`'s routes: sign-in → gate → simulated scan → scan log → sign-out.
/// XCUITest has no Swift Testing support, so this target stays on XCTest.
final class PoloGuardUITests: XCTestCase {
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testGuardSignsInScansAValidPassAndSignsOut() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()

        signIn(app, gateId: "main-gate", pin: "4321")
        allowCameraIfAsked()

        let demoMenu = app.buttons["gate.demoMenu"]
        XCTAssertTrue(demoMenu.waitForExistence(timeout: timeout))
        demoMenu.tap()
        app.buttons["Valid member pass"].tap()

        let verdict = app.descendants(matching: .any)["scanResult.verdict"]
        XCTAssertTrue(verdict.waitForExistence(timeout: timeout))
        XCTAssertTrue(verdict.label.contains("ALLOWED"), "Verdict was \(verdict.label)")
        app.buttons["scanResult.next"].tap()
        XCTAssertTrue(waitForDisappearance(of: verdict))

        app.buttons["gate.scanLog"].tap()
        let row = app.descendants(matching: .any)["scanLog.row"]
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertTrue(row.label.contains("Allowed"), "Row was \(row.label)")
        app.buttons["Done"].tap()

        app.buttons["gate.signOut"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Sign out' AND identifier != 'gate.signOut'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        XCTAssertTrue(app.textFields["signIn.gateId"].waitForExistence(timeout: timeout))
    }

    private func signIn(_ app: XCUIApplication, gateId: String, pin: String) {
        let gateField = app.textFields["signIn.gateId"]
        XCTAssertTrue(gateField.waitForExistence(timeout: timeout))
        gateField.tap()
        gateField.typeText(gateId)
        let pinField = app.secureTextFields["signIn.pin"]
        pinField.tap()
        pinField.typeText(pin)
        app.buttons["signIn.submit"].tap()
    }

    /// The gate asks for the camera on first show; whether the simulator prompts depends on its runtime.
    private func allowCameraIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) {
            allow.tap()
        }
    }

    private func waitForDisappearance(of element: XCUIElement) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }
}
