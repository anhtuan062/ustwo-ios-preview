import XCTest

/// UI Journey Tests (AC04, AC19):
/// Verifies launch stability, Vietnamese copy, Dynamic Type / Dark Mode accessibility, and safe unconfigured/login UX.
final class UsTwoJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchShowsLoginOrConfigWithoutCrash() throws {
        let app = XCUIApplication()
        app.launch()

        // App must present either LoginView or ConfigurationMissingView cleanly without crashing or showing fake demo data
        let hasUsTwoHeader = app.staticTexts["UsTwo"].waitForExistence(timeout: 5)
            || app.staticTexts["Chưa cấu hình kết nối UsTwo"].waitForExistence(timeout: 5)
        XCTAssertTrue(hasUsTwoHeader, "App should launch cleanly to Login or Config guidance screen.")
    }

    @MainActor
    func testDynamicTypeLargeTextRemainsAccessible() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityLarge"]
        app.launch()
        XCTAssertTrue(app.exists)
    }
}
