import XCTest

/// Opens the local test page in Safari itself (not the default browser) and
/// waits until the page has finished its checks; the page reports the results to
/// the test server. scripts/safari-check-device.sh runs this once per state
/// (protection off, on, site allowed) and sets the state from the command line.
///
/// The app is never launched from here: on a device, launching it through the
/// test framework left its Safari extensions switched off afterwards.
///
/// Environment: `TEST_RUNNER_CHECK_URL=http://<mac>:8765/?run=<label>`.
@MainActor
final class SafariPageTests: XCTestCase {
    func testOpenTestPageInSafari() throws {
        let urls = try XCTUnwrap(ProcessInfo.processInfo.environment["CHECK_URL"], "Set TEST_RUNNER_CHECK_URL")
            .split(separator: " ").map(String.init)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        // Bring Safari forward without killing it: a forced quit may make Safari
        // switch extensions off on its next start.
        safari.activate()
        for (index, urlText) in urls.enumerated() {
            try open(urlText, in: safari, name: "safari-page-\(index + 1)")
        }
    }

    /// Uses the extension's popup like a user: allow the test site, load the page,
    /// block it again, load the page. The page reports each load as
    /// "popup-allowed" and "popup-blocked"; the check script compares them with
    /// the runs made with protection off and on.
    func testPopupAllowsAndBlocksTheSite() throws {
        let base = try XCTUnwrap(ProcessInfo.processInfo.environment["CHECK_URL"], "Set TEST_RUNNER_CHECK_URL")
            .split(separator: " ").map(String.init)[0]
        let page = base.split(separator: "?")[0]
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.activate()

        try open("\(page)?run=popup-start", in: safari, name: "popup-start")
        try tapInPopup(safari, button: "Allow ads on this site", expectedState: "Ads and trackers are blocked on this site.")
        try open("\(page)?run=popup-allowed", in: safari, name: "popup-allowed")
        try tapInPopup(safari, button: "Block ads on this site", expectedState: "Nothing is blocked on this site.")
        try open("\(page)?run=popup-blocked", in: safari, name: "popup-blocked")
    }

    private func tapInPopup(_ safari: XCUIApplication, button title: String, expectedState: String) throws {
        // The extension is a row in the page menu of iOS 26 on an iPhone and a
        // button on an iPad and on iOS 27. A menu left open by an earlier step is
        // used as it is.
        let row = safari.cells["Your Adblocker"]
        let item = safari.buttons["Your Adblocker"]
        if !row.exists, !item.exists {
            // The page menu button: "PageFormatMenuButton" up to iOS 26,
            // "MoreMenuButton" on iOS 27.
            let menus = ["PageFormatMenuButton", "MoreMenuButton"].map { safari.buttons[$0] }
            let found = Date().addingTimeInterval(10)
            var menu = menus.first { $0.exists && $0.isHittable }
            while menu == nil, Date() < found {
                usleep(200_000)
                menu = menus.first { $0.exists && $0.isHittable }
            }
            try XCTUnwrap(menu, "No page menu button").tap()
        }
        let deadline = Date().addingTimeInterval(10)
        while !row.exists, !item.exists, Date() < deadline {
            usleep(200_000)
        }
        XCTAssertTrue(row.exists || item.exists, "The extension is not in the page menu")
        (row.exists ? row : item).tap()

        XCTAssertTrue(safari.staticTexts[expectedState].waitForExistence(timeout: 15), "Popup does not show: \(expectedState)")
        let button = safari.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Popup has no button: \(title)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "popup-\(title)"
        attachment.lifetime = .keepAlways
        add(attachment)
        button.tap()

        // When Safari reloaded the blockers the popup closes and the tab reloads;
        // otherwise the popup stays open with a hint to open the app.
        let hint = safari.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Saved.'")).firstMatch
        let closed = NSPredicate(format: "exists == false")
        let popupGone = XCTNSPredicateExpectation(predicate: closed, object: button)
        if XCTWaiter().wait(for: [popupGone], timeout: 40) == .completed {
            print("POPUP \(title): applied and reloaded")
        } else {
            print("POPUP \(title): not applied from the extension; hint shown: \(hint.exists)")
            XCTFail("The popup could not apply the change (hint shown: \(hint.exists))")
        }
    }

    private func open(_ urlText: String, in safari: XCUIApplication, name: String) throws {
        // Always work in a new tab so the user's open pages are left alone. In the
        // tab overview and on a page this button has different identifiers.
        let newTab = ["NewTabButton", "AddTabButton", "New Tab", "New tab", "Yeni Sekme"]
            .map { safari.buttons[$0] }
            .first { $0.exists && $0.isHittable }
        newTab?.tap()

        // The address field is a button until it is tapped, then a text field.
        let candidates = [
            safari.textFields["Address"],
            safari.buttons["Address"],
            safari.otherElements["Address"],
            safari.textFields["TabBarItemTitle"],
            safari.buttons["TabBarItemTitle"],
            safari.textFields.firstMatch,
        ]
        let deadline = Date().addingTimeInterval(15)
        var field: XCUIElement?
        while field == nil, Date() < deadline {
            field = candidates.first { $0.exists && $0.isHittable }
        }
        if field == nil {
            // A menu or popup may still be open from an earlier step; close it.
            safari.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            let retry = Date().addingTimeInterval(8)
            while field == nil, Date() < retry {
                field = candidates.first { $0.exists && $0.isHittable }
            }
        }
        if field == nil {
            print("SAFARI-ELEMENTS \(safari.debugDescription)")
        }
        let address = try XCTUnwrap(field, "No address field in Safari")
        address.tap()
        // After the popup reloaded the tab, the first tap may land while the bar
        // is still settling and the keyboard never comes up; tap again then.
        if !safari.keyboards.firstMatch.waitForExistence(timeout: 4) {
            let again = candidates.first { $0.exists && $0.isHittable } ?? address
            again.tap()
            _ = safari.keyboards.firstMatch.waitForExistence(timeout: 4)
        }
        safari.typeText(urlText + "\n")

        let summary = safari.staticTexts.containing(NSPredicate(format: "label CONTAINS 'as expected'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 40), "The test page did not finish: \(urlText)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("PAGE-SUMMARY \(summary.label)")
    }
}
