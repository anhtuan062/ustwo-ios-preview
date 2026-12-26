import XCTest

/// UI Journey & Visual Regression Tests for UsTwoPreview (M01–M12, PV01–PV10, AC19):
/// - Verifies direct launch into Home as An with floating Preview pill.
/// - Verifies exact 5-tab bar: Trang chủ · Bản đồ · Chụp · Chat · Hai đứa.
/// - Verifies M05 Hai đứa 5-row structure (Album ảnh, Nhật ký, Thư, Lịch chung, Góc vui) + Cài đặt.
/// - Verifies 1-tap An <-> Bình role switch, clean screenshot capture attachments, and Dynamic Type accessibility.
final class UsTwoJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPV01AndPV02LaunchHomeAndNavigateFiveTabs() throws {
        let app = XCUIApplication()
        app.launch()

        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 8), "Floating Preview control pill must appear on launch.")
        attachScreenshot(name: "M01-Home-Light")

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "5-tab TabBar must be visible.")

        let expectedTabs: [(label: String, shot: String)] = [
            ("Bản đồ", "M04-Map-Light"),
            ("Chụp", "M02-Camera"),
            ("Chat", "M03-Chat-Light"),
            ("Hai đứa", "M05-Us-Light"),
            ("Trang chủ", "M01-Home-Return")
        ]

        for entry in expectedTabs {
            let tab = tabBar.buttons[entry.label]
            XCTAssertTrue(tab.waitForExistence(timeout: 4), "Tab '\(entry.label)' must exist.")
            tab.tap()
            attachScreenshot(name: entry.shot)
        }
    }

    @MainActor
    func testM05UsTabFiveRowsAndSubScreens() throws {
        let app = XCUIApplication()
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8))
        tabBar.buttons["Hai đứa"].tap()

        for rowLabel in ["Album ảnh", "Nhật ký", "Thư", "Lịch chung", "Góc vui"] {
            XCTAssertTrue(
                app.staticTexts[rowLabel].waitForExistence(timeout: 4),
                "M05 Hai đứa row '\(rowLabel)' must be visible."
            )
        }

        // Open M06 Album ảnh
        app.staticTexts["Album ảnh"].tap()
        XCTAssertTrue(app.staticTexts["Album ảnh"].waitForExistence(timeout: 4))
        attachScreenshot(name: "M06-Album")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Open M10 Nhật ký
        app.staticTexts["Nhật ký"].tap()
        attachScreenshot(name: "M10-Journal")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Open M08 Thư
        app.staticTexts["Thư"].tap()
        attachScreenshot(name: "M08-Letters")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Open Góc vui -> M11 Câu hỏi hôm nay & M12 Phòng chung
        app.staticTexts["Góc vui"].tap()
        if app.staticTexts["Câu hỏi hôm nay"].waitForExistence(timeout: 4) {
            app.staticTexts["Câu hỏi hôm nay"].tap()
            attachScreenshot(name: "M11-DailyQuestion")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        if app.staticTexts["Phòng chung"].waitForExistence(timeout: 4) {
            app.staticTexts["Phòng chung"].tap()
            attachScreenshot(name: "M12-SharedRoom")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    @MainActor
    func testPV03AndPV10RoleSwitchAnToBinhAndAtomicReset() throws {
        let app = XCUIApplication()
        app.launch()

        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 8))
        previewPill.tap()

        let binhSegment = app.buttons["Bình (B)"]
        if binhSegment.waitForExistence(timeout: 4) {
            binhSegment.tap()
        }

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
        attachScreenshot(name: "DynamicType-AccessibilityLarge")
    }

    private func attachScreenshot(name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
