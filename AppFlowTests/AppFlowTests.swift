import XCTest

/// UI tests of the app's own screens. They start from default settings
/// (`-resetSettings`) and check that what the user changes is kept.
@MainActor
final class AppFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(reset: Bool, entitlement: String = "lifetime") {
        app.launchArguments = ["-skipSetup", "-AppleLanguages", "(en)", "-grantEntitlement", entitlement]
            + (reset ? ["-resetSettings"] : [])
        app.launch()
        XCTAssertTrue(app.navigationBars["Your Adblocker"].waitForExistence(timeout: 20))
        waitUntilIdle()
    }

    /// Rules are rebuilt after every change; wait until the progress texts are gone.
    private func waitUntilIdle(timeout: TimeInterval = 120) {
        let busy = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '…'"))
        let deadline = Date().addingTimeInterval(timeout)
        // Give the app a moment to start working before checking.
        Thread.sleep(forTimeInterval: 1.5)
        while busy.count > 0, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(busy.count, 0, "The app is still working")
    }

    private func toggle(_ identifier: String) -> XCUIElement {
        let element = app.switches[identifier]
        for _ in 0..<6 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        return element
    }

    private func flip(_ element: XCUIElement) {
        let before = element.value as? String
        // The value follows the saved settings, which change a moment after the tap.
        func changed() -> Bool {
            let deadline = Date().addingTimeInterval(4)
            while Date() < deadline {
                if (element.value as? String) != before { return true }
                Thread.sleep(forTimeInterval: 0.2)
            }
            return false
        }
        element.switches.firstMatch.exists ? element.switches.firstMatch.tap() : element.tap()
        if !changed() {
            // Tapping the middle of a wide row can miss the control itself.
            element.tap()
        }
        XCTAssertTrue(changed(), "The switch did not change")
    }

    func testDefaultCategoriesAndTheyStayAfterRelaunch() {
        launch(reset: true)
        let expected = ["ads": "1", "privacy": "1", "social": "0", "cookies": "0", "popups": "1", "annoyances": "0", "security": "1"]
        for (name, value) in expected.sorted(by: { $0.key < $1.key }) {
            XCTAssertEqual(toggle("category-\(name)").value as? String, value, name)
        }
        app.terminate()
        launch(reset: false)
        for (name, value) in expected.sorted(by: { $0.key < $1.key }) {
            XCTAssertEqual(toggle("category-\(name)").value as? String, value, "\(name) after relaunch")
        }
    }

    func testChangingACategoryIsKeptAndOthersAreUntouched() {
        launch(reset: true)
        flip(toggle("category-cookies"))
        waitUntilIdle()
        XCTAssertEqual(toggle("category-cookies").value as? String, "1")

        app.terminate()
        launch(reset: false)
        XCTAssertEqual(toggle("category-cookies").value as? String, "1", "cookies after relaunch")
        for name in ["ads", "privacy", "popups", "security"] {
            XCTAssertEqual(toggle("category-\(name)").value as? String, "1", "\(name) must stay on")
        }
        for name in ["social", "annoyances"] {
            XCTAssertEqual(toggle("category-\(name)").value as? String, "0", "\(name) must stay off")
        }
    }

    func testTurningProtectionOffAndOnKeepsTheCategories() {
        launch(reset: true)
        let protection = app.switches["protection"]
        flip(protection)
        waitUntilIdle()
        XCTAssertTrue(app.staticTexts["Protection is off"].exists)
        flip(protection)
        waitUntilIdle()
        for name in ["ads", "privacy", "popups", "security"] {
            XCTAssertEqual(toggle("category-\(name)").value as? String, "1", "\(name) after protection off and on")
        }
    }

    func testAllowedSites() {
        launch(reset: true)
        let row = app.buttons["allowed-sites"].exists ? app.buttons["allowed-sites"] : app.staticTexts["Allowed sites"]
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars["Allowed sites"].waitForExistence(timeout: 10))

        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("not a site")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Enter a site address such as example.com."].waitForExistence(timeout: 5))

        // The rejected text stays in the field so it can be corrected; clear it.
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "not a site".count))
        field.typeText("https://www.Example.org/some/page?x=1")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["example.org"].waitForExistence(timeout: 10), "The address was not normalized and added")
        waitUntilIdle()

        app.buttons["Remove example.org"].tap()
        XCTAssertFalse(app.staticTexts["example.org"].waitForExistence(timeout: 3))
    }

    // MARK: - Trial and purchase screens

    func testWithoutAPurchaseProtectionIsLockedAndTheTermsAreShown() {
        launch(reset: true, entitlement: "none")
        XCTAssertTrue(app.staticTexts["Protection is not active"].exists)
        XCTAssertFalse(app.switches["protection"].isEnabled, "Protection cannot be switched on without a trial or purchase")

        app.buttons["license-row"].tap()
        XCTAssertTrue(app.staticTexts["Try Your Adblocker free for 7 days"].waitForExistence(timeout: 10))
        // Guideline 3.1.1: duration, what ends, and the price, before the trial starts.
        let terms = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'free for 7 days' AND label CONTAINS 'all protection turns off' AND label CONTAINS 'one-time purchase'")).firstMatch
        XCTAssertTrue(terms.exists, "The trial terms are not on the purchase screen")
        XCTAssertTrue(app.buttons["start-trial"].exists)
        XCTAssertTrue(app.buttons["buy-lifetime"].exists)
        XCTAssertTrue(app.buttons["restore"].exists)
        // The licence notice belongs to Settings only.
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'GPL' OR label CONTAINS[c] 'source code'")).firstMatch.exists)
        app.buttons["close-paywall"].tap()
        XCTAssertTrue(app.staticTexts["Protection is not active"].waitForExistence(timeout: 5))
    }

    func testDuringTheTrialTheDaysLeftAreShown() {
        launch(reset: true, entitlement: "trial")
        XCTAssertTrue(app.staticTexts["Protection is on"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Free trial: 5 days left"].exists)
        app.buttons["license-row"].tap()
        XCTAssertTrue(app.staticTexts["Keep your protection"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["start-trial"].exists, "A trial cannot be started twice")
        XCTAssertTrue(app.buttons["buy-lifetime"].exists)
    }

    func testAfterTheTrialProtectionIsLocked() {
        launch(reset: true, entitlement: "expired")
        XCTAssertTrue(app.staticTexts["Protection is not active"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Your free trial has ended"].exists)
        app.buttons["license-row"].tap()
        XCTAssertTrue(app.buttons["buy-lifetime"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["start-trial"].exists)
        XCTAssertTrue(app.buttons["restore"].exists)
    }

    func testWithLifetimeAccessNothingIsOffered() {
        launch(reset: true, entitlement: "lifetime")
        XCTAssertTrue(app.staticTexts["Protection is on"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["license-row"].exists)
    }

    // MARK: - Licence notice placement

    /// The open-source licence notice lives in Settings → About only.
    func testLicenceNoticeIsOnlyUnderSettingsAbout() {
        let notice = NSPredicate(format: "label CONTAINS[c] 'GPL' OR label CONTAINS[c] 'General Public License' OR label CONTAINS[c] 'source code' OR label CONTAINS[c] 'open-source' OR label CONTAINS[c] 'open source'")
        func assertNoNotice(_ screen: String) {
            XCTAssertFalse(app.staticTexts.containing(notice).firstMatch.exists, "\(screen) mentions the licence or the source code")
            XCTAssertFalse(app.buttons.containing(notice).firstMatch.exists, "\(screen) has a licence or source link")
        }

        // Purchase screen and home screen, top to bottom.
        launch(reset: true, entitlement: "none")
        assertNoNotice("Home (top)")
        app.buttons["license-row"].tap()
        XCTAssertTrue(app.buttons["restore"].waitForExistence(timeout: 10))
        assertNoNotice("Purchase screen")
        app.buttons["close-paywall"].tap()
        for _ in 0..<5 {
            app.swipeUp()
            assertNoNotice("Home (scrolled)")
        }
        app.terminate()

        // Setup screen.
        app.launchArguments = ["-showSetup", "-AppleLanguages", "(en)", "-grantEntitlement", "lifetime"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Welcome to Your Adblocker"].waitForExistence(timeout: 20))
        assertNoNotice("Setup screen")
        app.terminate()

        // DNS screen, then Settings.
        launch(reset: false, entitlement: "lifetime")
        let dns = app.buttons["dns-protection"]
        for _ in 0..<6 where !(dns.exists && dns.isHittable) { app.swipeUp() }
        dns.tap()
        XCTAssertTrue(app.navigationBars["DNS protection"].waitForExistence(timeout: 10))
        assertNoNotice("DNS screen")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        let row = app.buttons["open-source-licenses"]
        XCTAssertTrue(row.exists, "Settings → About must offer the licences")
        row.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'GNU General Public License, version 3'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'without any warranty'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["SafariConverterLib"].exists)
        XCTAssertTrue(app.staticTexts["Source code"].exists)
    }
}
