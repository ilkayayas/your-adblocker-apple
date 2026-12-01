import XCTest

/// Turns our Safari extensions on in Settings, the way a user would:
/// Settings → Apps → Safari → Extensions → each "Your Adblocker" entry (six
/// content blockers and the web extension, which also gets "All Websites: Allow").
/// Used to prepare a simulator or a development device. Works with English and
/// Turkish system languages.
@MainActor
final class EnableBlockersTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    @MainActor
    func testEnableAllContentBlockers() throws {
        continueAfterFailure = false
        settings.terminate()
        settings.launch()
        dismissInterruptions()
        if isWide {
            // iPad: two columns. "Apps" is at the bottom of the sidebar, which
            // scrolls on its own; the sidebar's only button is the microphone of
            // its search field, so nothing is tapped there by position in a bar.
            let apps = settings.cells.containing(NSPredicate(format: "label IN %@", ["Apps", "Uygulamalar"])).firstMatch
            for _ in 0..<12 where !(apps.exists && apps.isHittable) {
                settings.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.7))
                    .press(forDuration: 0.1, thenDragTo: settings.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)))
            }
            XCTAssertTrue(apps.exists, dump("Could not find Apps in the sidebar"))
            apps.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            try open(["Safari"], what: "Safari")
        } else {
            // Settings reopens on the page it showed last; go back to the top level.
            for _ in 0..<6 {
                let back = settings.navigationBars.buttons.firstMatch
                guard back.exists, back.isHittable else { break }
                back.tap()
            }
            try open(["Apps", "Uygulamalar"], what: "Apps")
            try openSafariInAppsList()
        }
        try open(["Extensions", "Uzantılar"], what: "Extensions")

        let predicate = NSPredicate(format: "label CONTAINS[c] 'Your Adblocker'")
        let rows = settings.cells.containing(predicate)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), dump("No Your Adblocker entries"))
        let count = rows.count
        XCTAssertEqual(count, 7, dump("Expected six content blockers and the web extension"))

        // The list can reorder while entries are switched on, so walk it by name.
        let names = (0..<count).map { rows.element(boundBy: $0).staticTexts.matching(predicate).firstMatch.label }
        XCTAssertEqual(Set(names).count, 7, "Entries are not distinct: \(names)")
        for name in names {
            let row = settings.cells.containing(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), dump("Lost \(name)"))
            scrollTo(row)
            row.tap()

            let toggle = settings.switches.firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), dump("No switch for \(name)"))
            if (toggle.value as? String) != "1" {
                toggle.tap()
                if (toggle.value as? String) != "1" {
                    toggle.switches.firstMatch.tap()
                }
            }
            XCTAssertEqual(toggle.value as? String, "1", "\(name) is not enabled")
            // The entry without a suffix is the web extension: it also needs
            // permission for all websites, or its rules and popup do nothing.
            if !name.contains("—") {
                try allowOnAllWebsites()
            }
            print("ENABLED \(name)")
            goBack()
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), dump("Did not return to the list"))
        }
    }

    /// On the web extension's page: "All Websites" → "Allow". The rows are found
    /// by position so that this works in any system language: the permission row
    /// is the last one, and the choices are Ask, Deny, Allow.
    private func allowOnAllWebsites() throws {
        let rows = settings.cells
        let permission = rows.element(boundBy: rows.count - 1)
        for _ in 0..<6 where !permission.isHittable { settings.swipeUp(velocity: 700) }
        permission.tap()
        // Ask, Deny, Allow are the last three rows; on an iPad the sidebar's rows come first.
        let allow = settings.cells.element(boundBy: settings.cells.count - 1)
        XCTAssertTrue(allow.waitForExistence(timeout: 10), dump("No permission choices"))
        allow.tap()
        goBack()
        XCTAssertTrue(settings.switches.firstMatch.waitForExistence(timeout: 10), dump("Did not return to the extension page"))
    }

    /// True on an iPad, where Settings shows a sidebar next to the content.
    private var isWide: Bool {
        settings.windows.firstMatch.frame.width > 700
    }

    /// The back button of the page being shown. On an iPad it sits in the content
    /// column's bar, not in the first bar of the window.
    private func goBack() {
        let named = settings.buttons["BackButton"]
        if named.exists, named.isHittable {
            named.tap()
        } else {
            settings.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// Closes prompts that Settings may show on top, such as "Enable Dictation?".
    private func dismissInterruptions() {
        for label in ["Not Now", "Şimdi Değil"] {
            let button = settings.buttons[label]
            if button.exists, button.isHittable {
                button.tap()
            }
        }
    }

    /// The Apps list is long; typing into its search field is much faster than scrolling.
    private func openSafariInAppsList() throws {
        let search = settings.searchFields.firstMatch
        if search.waitForExistence(timeout: 5), search.isHittable {
            search.tap()
            search.typeText("Safari")
            let predicate = NSPredicate(format: "label == 'Safari'")
            let result = settings.cells.containing(predicate).firstMatch
            if result.waitForExistence(timeout: 5), result.isHittable {
                result.tap()
                return
            }
        }
        try open(["Safari"], what: "Safari")
    }

    @MainActor
    private func open(_ labels: [String], what: String) throws {
        let predicate = NSPredicate(format: "label IN %@", labels)
        let candidates = [settings.cells.containing(predicate).firstMatch,
                          settings.buttons.matching(predicate).firstMatch,
                          settings.staticTexts.matching(predicate).firstMatch]
        // Slow swipes: a fast flick can fly past the row between two checks.
        for _ in 0..<80 {
            if let element = candidates.first(where: { $0.exists && $0.isHittable }) {
                element.tap()
                return
            }
            settings.swipeUp(velocity: 700)
        }
        XCTFail(dump("Could not find \(what) in Settings"))
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<10 where !element.isHittable {
            settings.swipeUp()
        }
    }

    /// Visible labels, to make failures on another language or OS version readable.
    @MainActor
    private func dump(_ message: String) -> String {
        let labels = settings.staticTexts.allElementsBoundByIndex.prefix(60).map(\.label)
        return "\(message). On screen: \(labels)"
    }
}
