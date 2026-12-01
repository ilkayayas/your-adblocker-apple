import XCTest

/// Selects (or deselects) our DNS configuration in Settings, the step iOS
/// requires from the user for Native mode:
/// Settings → General → VPN & Device Management → DNS → Your Adblocker.
/// Environment: `TEST_RUNNER_DNS_CHOICE=app` (default), `automatic`, or `show`
/// (only opens the page and takes a screenshot).
@MainActor
final class SelectDNSTests: XCTestCase {
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    func testSelectDNSConfiguration() throws {
        continueAfterFailure = false
        let wantsApp = ProcessInfo.processInfo.environment["DNS_CHOICE"] != "automatic"
        settings.terminate()
        settings.launch()
        for _ in 0..<6 {
            let back = settings.navigationBars.buttons.firstMatch
            guard back.exists, back.isHittable else { break }
            back.tap()
        }
        try open(["General", "Genel"])
        try open(["VPN & Device Management", "VPN ve Aygıt Yönetimi", "VPN & Device Management, "])
        if ProcessInfo.processInfo.environment["DNS_CHOICE"] == "vpnpage" {
            // Only report what the VPN & Device Management page lists.
            sleep(2)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "vpn-page"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("VPN-PAGE texts: \(settings.staticTexts.allElementsBoundByIndex.map(\.label))")
            return
        }
        try open(["DNS"])

        if ProcessInfo.processInfo.environment["DNS_CHOICE"] == "show" {
            sleep(1)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "dns-settings"
            attachment.lifetime = .keepAlways
            add(attachment)
            print("DNS-PAGE cells: \(settings.cells.allElementsBoundByIndex.map(\.label))")
            return
        }
        let choice = wantsApp
            ? settings.cells.containing(NSPredicate(format: "label CONTAINS 'Your Adblocker'")).firstMatch
            : settings.cells.containing(NSPredicate(format: "label IN %@", ["Automatic", "Otomatik"])).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10), dump("No such DNS choice"))
        choice.tap()
        sleep(2)
        print("DNS-CHOICE selected \(wantsApp ? "Your Adblocker" : "Automatic"); cells: \(settings.cells.allElementsBoundByIndex.map(\.label))")
    }

    private func open(_ labels: [String]) throws {
        let predicate = NSPredicate(format: "label IN %@ OR label BEGINSWITH %@", labels, labels[0])
        let candidates = [settings.cells.containing(predicate).firstMatch,
                          settings.buttons.matching(predicate).firstMatch,
                          settings.staticTexts.matching(predicate).firstMatch]
        for _ in 0..<40 {
            if let element = candidates.first(where: { $0.exists && $0.isHittable }) {
                element.tap()
                return
            }
            settings.swipeUp(velocity: 700)
        }
        XCTFail(dump("Could not find \(labels[0]) in Settings"))
    }

    private func dump(_ message: String) -> String {
        "\(message). On screen: \(settings.staticTexts.allElementsBoundByIndex.prefix(50).map(\.label))"
    }
}
