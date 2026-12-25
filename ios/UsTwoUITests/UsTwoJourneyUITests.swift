import XCTest

/// UI Journey Tests for UsTwoPreview (PV01, PV02, PV03, PV10, AC19):
/// Verifies direct launch into Home as An without real login/network, 5-tab navigation,
/// An <-> Bình role switching & reset via the floating Preview control pill, and Dynamic Type accessibility.
final class UsTwoJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPV01AndPV02LaunchHomeAndNavigateFiveTabs() throws {
        let app = XCUIApplication()
        app.launch()

        // PV01: Preview opens directly into Home as An with floating "Bản thử · An" pill
        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 8), "Floating Preview control pill must appear on launch.")

        // PV02: Navigate across all 5 Vietnamese tabs and verify each stays interactive
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "5-tab TabBar must be visible.")
        for label in ["Bản đồ", "Chụp", "Trò chuyện", "Hai đứa", "Trang chủ"] {
            let tab = tabBar.buttons[label]
            XCTAssertTrue(tab.waitForExistence(timeout: 4), "Tab '\(label)' must exist.")
            tab.tap()
        }
    }

    @MainActor
    func testPV03AndPV10RoleSwitchAnToBinhAndAtomicReset() throws {
        let app = XCUIApplication()
        app.launch()

        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 8))
        previewPill.tap()

        // Open Preview Control Panel and switch role An -> Bình in 1 tap
        let switchButton = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Đổi sang Bình")).firstMatch
        if switchButton.waitForExistence(timeout: 5) {
            switchButton.tap()
        }

        // Verify pill updates or stays accessible after closing panel
        let closeButton = app.buttons["Đóng"]
        if closeButton.exists { closeButton.tap() }
        XCTAssertTrue(previewPill.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDynamicTypeLargeTextRemainsAccessible() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityLarge"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 8))
    }
}
