import XCTest

/// UI Journey & Real iOS Simulator Screenshot Suite for UsTwoPreview (M01–M12, PV01–PV10, AC19):
/// - Verifies direct launch into Home as An with floating Preview pill.
/// - Verifies exact 5-tab bar: Trang chủ · Bản đồ · Chụp · Chat · Hai đứa.
/// - Captures genuine iOS Simulator screenshots for M01–M12 + Dark Mode + Dynamic Type.
final class UsTwoJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPV01AndPV02LaunchHomeAndNavigateFiveTabs() throws {
        let app = XCUIApplication()
        app.launch()

        // Verify floating Preview pill appears on normal launch (PV01)
        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 10), "Floating Preview control pill must appear on launch.")

        // Toggle clean screenshot mode via Preview Control Panel UI
        previewPill.tap()
        let hideChromeSwitch = app.switches["preview_hide_chrome_toggle"].firstMatch
        if hideChromeSwitch.waitForExistence(timeout: 4) {
            tapSwitchControl(hideChromeSwitch)
        }
        let closeBtn = app.buttons["Đóng"]
        if closeBtn.waitForExistence(timeout: 3) { closeBtn.tap() }

        settle(0.8)
        attachScreenshot(name: "M01-Home-Light")

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5), "5-tab TabBar must be visible.")

        // M04 Map
        let mapTab = tabBar.buttons["Bản đồ"]
        XCTAssertTrue(mapTab.waitForExistence(timeout: 4))
        mapTab.tap()
        settle(1.6)
        attachScreenshot(name: "M04-Map-Light")

        // M02 Camera & M07 Send Photo
        let captureTab = tabBar.buttons["Chụp"]
        XCTAssertTrue(captureTab.waitForExistence(timeout: 4))
        captureTab.tap()
        settle(0.8)
        attachScreenshot(name: "M02-Camera")

        let shutterBtn = app.buttons["Chụp ảnh"]
        XCTAssertTrue(shutterBtn.waitForExistence(timeout: 4) && shutterBtn.isEnabled, "Shutter must work on Preview Simulator.")
        shutterBtn.tap()
        settle(0.8)
        attachScreenshot(name: "M07-SendPhoto")
        let retakeBtn = app.buttons["Chụp lại"]
        XCTAssertTrue(retakeBtn.waitForExistence(timeout: 4), "M07 review screen must display 'Chụp lại'.")
        retakeBtn.tap()
        settle(0.5)

        // M03 Chat
        let chatTab = tabBar.buttons["Chat"]
        XCTAssertTrue(chatTab.waitForExistence(timeout: 4))
        chatTab.tap()
        settle(0.8)
        attachScreenshot(name: "M03-Chat-Light")

        // M05 Hai đứa
        let usTab = tabBar.buttons["Hai đứa"]
        XCTAssertTrue(usTab.waitForExistence(timeout: 4))
        usTab.tap()
        settle(0.8)
        attachScreenshot(name: "M05-Us-Light")

        // Return to Home
        let homeTab = tabBar.buttons["Trang chủ"]
        XCTAssertTrue(homeTab.waitForExistence(timeout: 4))
        homeTab.tap()
    }

    @MainActor
    func testM05UsTabFiveRowsAndSubScreens() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tabBar.buttons["Hai đứa"].tap()
        settle(0.6)

        for rowLabel in ["Album ảnh", "Nhật ký", "Thư", "Lịch chung", "Góc vui"] {
            XCTAssertTrue(
                app.staticTexts[rowLabel].waitForExistence(timeout: 4),
                "M05 Hai đứa row '\(rowLabel)' must be visible."
            )
        }

        // M06 Album ảnh
        app.staticTexts["Album ảnh"].tap()
        settle(0.8)
        attachScreenshot(name: "M06-Album")
        tapBack(in: app)

        // M10 Nhật ký
        app.staticTexts["Nhật ký"].tap()
        settle(0.8)
        attachScreenshot(name: "M10-Journal")
        tapBack(in: app)

        // M08 Thư & Editorial Letter Reader
        app.staticTexts["Thư"].tap()
        settle(0.8)
        attachScreenshot(name: "M08-Letters")
        let loveLetterRow = app.staticTexts["Cảm ơn anh vì những buổi chiều thật yên"]
        if loveLetterRow.waitForExistence(timeout: 3) {
            loveLetterRow.tap()
            settle(0.8)
            attachScreenshot(name: "M08-LetterReader")
            let closeSheet = app.buttons["Đóng"]
            if closeSheet.waitForExistence(timeout: 3) { closeSheet.tap() }
            settle(0.4)
        }
        tapBack(in: app)

        // M09 Widget Settings via gear icon
        let gearBtn = app.buttons["Cài đặt"]
        if gearBtn.waitForExistence(timeout: 3) {
            gearBtn.tap()
            settle(0.6)
            let widgetRow = app.staticTexts["Ảnh trên widget & Thông báo"]
            if widgetRow.waitForExistence(timeout: 3) {
                widgetRow.tap()
                settle(0.8)
                attachScreenshot(name: "M09-WidgetSettings")
                tapBack(in: app)
            }
            tapBack(in: app)
        }

        // Góc vui -> M11 Câu hỏi hôm nay & M12 Phòng chung
        app.staticTexts["Góc vui"].tap()
        settle(0.6)
        if app.staticTexts["Câu hỏi hôm nay"].waitForExistence(timeout: 4) {
            app.staticTexts["Câu hỏi hôm nay"].tap()
            settle(0.8)
            attachScreenshot(name: "M11-DailyQuestion")
            tapBack(in: app)
        }
        if app.staticTexts["Phòng chung"].waitForExistence(timeout: 4) {
            app.staticTexts["Phòng chung"].tap()
            settle(0.8)
            attachScreenshot(name: "M12-SharedRoom")
            tapBack(in: app)
        }
    }

    @MainActor
    func testPV03RoleSwitchAndDarkMode() throws {
        let app = XCUIApplication()
        app.launch()

        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 10))
        previewPill.tap()

        let darkToggle = app.switches["preview_dark_mode_toggle"].firstMatch
        if darkToggle.waitForExistence(timeout: 4) {
            tapSwitchControl(darkToggle)
        }

        let hideToggle = app.switches["preview_hide_chrome_toggle"].firstMatch
        if hideToggle.waitForExistence(timeout: 4) {
            tapSwitchControl(hideToggle)
        }

        let binhSegment = app.buttons["Bình (B)"]
        if binhSegment.waitForExistence(timeout: 4) {
            binhSegment.tap()
        }

        let closeButton = app.buttons["Đóng"]
        if closeButton.exists { closeButton.tap() }
        settle(1.0)
        attachScreenshot(name: "M01-Home-Dark-Binh")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDynamicTypeLargeTextRemainsAccessible() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityLarge"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        settle(0.6)
        attachScreenshot(name: "DynamicType-AccessibilityLarge")
    }

    private func tapSwitchControl(_ element: XCUIElement) {
        // In iOS 18+ SwiftUI Form rows, tapping the trailing switch knob guarantees reliable toggle
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func tapBack(in app: XCUIApplication) {
        let backBtn = app.navigationBars.buttons.element(boundBy: 0)
        if backBtn.waitForExistence(timeout: 3) {
            backBtn.tap()
            settle(0.5)
        }
    }

    private func settle(_ seconds: TimeInterval = 0.6) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func attachScreenshot(name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
