import XCTest

/// UsTwo V6 UI Journey & Real iOS Simulator Screenshot Suite (V6-01..V6-22, M01–M12, R01–R18):
/// - Verifies V6-01/V6-02/V6-03: "Hôm nay", the current Home shortcut's unread badge,
///   and the out-of-order seen flow in the Moments tab (08:20 -> 2 -> 08:12 -> 1 -> 08:16 -> 0).
/// - Captures unique hyphenated PNG screenshots across all 5 V6 tabs, sub-screens, Dark Mode & Dynamic Type.
final class UsTwoJourneyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testWidgetLinkRequiresExplicitApprovalAndSupportsCancel() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots"]
        let link = try XCTUnwrap(URL(string: "ustwo://pair?purpose=scriptable&code=AQ23WE"))
        app.open(link)
        let code = app.staticTexts["widget.approval.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 12))
        XCTAssertEqual(code.label, "AQ23WE")
        XCTAssertTrue(app.staticTexts["Scriptable"].exists)
        XCTAssertFalse(app.staticTexts["Đã duyệt. Hãy mở Scriptable và chọn Kiểm tra sau duyệt."].exists)
        app.buttons["Hủy"].tap()
        XCTAssertTrue(app.staticTexts["Chỉ trên Widget"].waitForExistence(timeout: 5))
        XCTAssertFalse(code.exists)
        app.open(link)
        let allow = app.buttons["widget.approval.allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        attachScreenshot(name: "W03-Confirm-Scriptable")
        allow.tap()
        XCTAssertTrue(app.staticTexts["Đã duyệt. Hãy mở Scriptable và chọn Kiểm tra sau duyệt."].waitForExistence(timeout: 6))
    }

    @MainActor
    func testV6FiveMainTabsAndUnseenFlow() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 12), "5-tab TabBar must be visible.")

        // V6-01: Verify V6 Home layout (NO old Nhớ/Ôm/Hôn QuickTouch row on Home!)
        XCTAssertTrue(app.staticTexts["Hôm nay"].waitForExistence(timeout: 6), "V6 Home must display 'Hôm nay' header.")
        XCTAssertFalse(app.buttons["Nhớ"].exists, "V6-01 violation: QuickTouch 'Nhớ' must NOT appear on Home.")

        // V6-02: The Home shortcut is a navigation preview, so it must not mark a photo seen.
        // The seeded 08:12, 08:16 and 08:20 partner photos are unread until the Moments feed displays them.
        let unseenBtn = app.buttons["home_unseen_button"]
        XCTAssertTrue(unseenBtn.waitForExistence(timeout: 5), "V6-02: Unseen button must appear on launch.")
        let threeUnreadPred = NSPredicate(format: "label CONTAINS '3 mới'")
        let threeUnreadExp = XCTNSPredicateExpectation(predicate: threeUnreadPred, object: unseenBtn)
        XCTAssertEqual(XCTWaiter.wait(for: [threeUnreadExp], timeout: 4.5), .completed, "V6-02: Home shortcut should show all three unread partner photos before opening the feed.")
        attachScreenshot(name: "V6-M01-Home-3Unread-Light-An")

        // Open the latest (08:20) partner photo. Once it is fully visible for >=1 second, two remain.
        unseenBtn.tap()
        let captureUnread = app.buttons["capture_unseen_button"]
        let twoUnreadPred = NSPredicate(format: "label CONTAINS '2 khoảnh khắc chưa xem'")
        let twoUnreadExp = XCTNSPredicateExpectation(predicate: twoUnreadPred, object: captureUnread)
        XCTAssertEqual(XCTWaiter.wait(for: [twoUnreadExp], timeout: 4.5), .completed, "V6-02: Moments feed must decrement to two unread after 08:20 qualifies (>=1s).")
        attachScreenshot(name: "C01-Moments-Feed")

        // C02: The sender selector is anchored below the filter label and exposes all three real roles.
        let filterButton = app.buttons["moment_sender_filter_button"]
        XCTAssertTrue(filterButton.exists, "C02: Sender filter control must be visible in the Moments header.")
        filterButton.tap()
        XCTAssertTrue(app.buttons["moment_filter_option_all"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["moment_filter_option_partner"].exists)
        XCTAssertTrue(app.buttons["moment_filter_option_mine"].exists)
        attachScreenshot(name: "C02-Moments-Sender-Filter")
        app.buttons["moment_filter_option_all"].tap()

        // V6-03: Tap "2 chưa xem" -> jumps to oldest unseen (08:12), waits >=1s -> decrements to 1,
        // tap again -> 08:16 -> disappears!
        XCTAssertTrue(captureUnread.exists, "V6-03: Capture must expose the unread-moments control.")
        captureUnread.tap()
        let oneUnreadPred = NSPredicate(format: "label CONTAINS '1 khoảnh khắc chưa xem'")
        let oneUnreadExp = XCTNSPredicateExpectation(predicate: oneUnreadPred, object: captureUnread)
        XCTAssertEqual(XCTWaiter.wait(for: [oneUnreadExp], timeout: 12), .completed, "V6-03: 1 unseen moment (08:16) should remain after viewing 08:12 >=1s.")
        attachScreenshot(name: "C03-Moments-Oldest-Unseen")
        captureUnread.tap()
        let zeroUnreadPred = NSPredicate(format: "exists == false")
        let zeroUnreadExp = XCTNSPredicateExpectation(predicate: zeroUnreadPred, object: captureUnread)
        XCTAssertEqual(XCTWaiter.wait(for: [zeroUnreadExp], timeout: 12), .completed, "V6-03: Unseen indicator must hide once all unseen photos have been viewed >=1s.")

        // Tab 2: Bản đồ (02-Ban-do.png)
        let mapTab = tabBar.buttons["Bản đồ"]
        XCTAssertTrue(mapTab.waitForExistence(timeout: 4))
        mapTab.tap()
        settle(3.2)
        attachScreenshot(name: "V6-M04-Map-Light")

        // Tab 3: Khoảnh khắc (03-Khoanh-khac.png) & M07 SendPhoto
        let captureTab = tabBar.buttons["Khoảnh khắc"]
        XCTAssertTrue(captureTab.waitForExistence(timeout: 4))
        captureTab.tap()
        settle(0.9)
        attachScreenshot(name: "V6-M02-Camera")

        let shutterBtn = app.buttons["Chụp ảnh"]
        XCTAssertTrue(shutterBtn.waitForExistence(timeout: 4) && shutterBtn.isEnabled, "Preview shutter must be active.")
        shutterBtn.tap()
        settle(0.8)
        attachScreenshot(name: "V6-M07-SendPhoto")
        let retakeBtn = app.buttons["Chụp lại"]
        XCTAssertTrue(retakeBtn.waitForExistence(timeout: 4), "M07 review must show 'Chụp lại'.")
        retakeBtn.tap()
        settle(0.5)

        // Tab 4: Chat (04-Chat.png)
        let chatTab = tabBar.buttons["Chat"]
        XCTAssertTrue(chatTab.waitForExistence(timeout: 4))
        chatTab.tap()
        settle(1.0)
        attachScreenshot(name: "V6-M03-Chat-Light")

        // Tab 5: Hai đứa (05-Hai-dua.png)
        let usTab = tabBar.buttons["Hai đứa"]
        XCTAssertTrue(usTab.waitForExistence(timeout: 4))
        usTab.tap()
        settle(0.9)
        attachScreenshot(name: "V6-M05-Us-Light")

        // Return to Home & verify selection preserved (V6-01)
        let homeTab = tabBar.buttons["Hôm nay"]
        XCTAssertTrue(homeTab.waitForExistence(timeout: 4))
        homeTab.tap()
        settle(0.5)
        XCTAssertTrue(app.staticTexts["Hôm nay"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testT09PickerFixturesAndT10MediaPreviewControls() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["preview_control_pill"].waitForExistence(timeout: 12))

        app.buttons["preview_control_pill"].tap()
        let pickerScenario = app.buttons["T09: Chọn ảnh & video"]
        revealPreviewScenario(pickerScenario, in: app)
        pickerScenario.tap()
        XCTAssertTrue(app.staticTexts["Đã áp dụng kịch bản: T09: Chọn ảnh & video."].waitForExistence(timeout: 8))
        app.buttons["Đóng"].tap()

        let photoChoice = app.buttons["Chọn ảnh mèo mẫu"]
        XCTAssertTrue(photoChoice.waitForExistence(timeout: 5))
        photoChoice.tap()
        XCTAssertTrue(app.staticTexts["Gửi ảnh"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Chỉ xem 1 lần"].exists, "One-time viewing toggle was removed from Chat photo composer.")
        app.buttons["Hủy"].tap()

        app.buttons["preview_control_pill"].tap()
        let videoScenario = app.buttons["T10B: Soạn video 12 giây"]
        revealPreviewScenario(videoScenario, in: app)
        videoScenario.tap()
        XCTAssertTrue(app.staticTexts["Đã áp dụng kịch bản: T10B: Soạn video 12 giây."].waitForExistence(timeout: 8))
        app.buttons["Đóng"].tap()

        XCTAssertTrue(app.staticTexts["Gửi video"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Bật tiếng xem trước"].exists)
        XCTAssertTrue(app.buttons["Phát video xem trước"].exists)
        XCTAssertTrue(app.sliders["Vị trí phát video"].exists)
        XCTAssertTrue(app.staticTexts["Đã chọn 0:12 / 0:12"].exists)
    }

    @MainActor
    func testT07StickerGridAndT08VoiceRecordingPlaybackStates() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["preview_control_pill"].waitForExistence(timeout: 12))

        app.buttons["preview_control_pill"].tap()
        let stickerScenario = app.buttons["T07: Chọn nhãn dán"]
        revealPreviewScenario(stickerScenario, in: app)
        stickerScenario.tap()
        XCTAssertTrue(app.staticTexts["Đã áp dụng kịch bản: T07: Chọn nhãn dán."].waitForExistence(timeout: 8))
        app.buttons["Đóng"].tap()

        for label in [
            "Gửi nhãn dán Ôm một cái", "Gửi nhãn dán Nhớ nhiều", "Gửi nhãn dán Đi cà phê nha",
            "Gửi nhãn dán Ngủ ngon nhé", "Gửi nhãn dán Cố lên", "Gửi nhãn dán Làm hòa nhé"
        ] {
            XCTAssertTrue(app.buttons[label].waitForExistence(timeout: 4), "T07 sticker should be reachable: \(label)")
        }

        app.buttons["preview_control_pill"].tap()
        let recordingScenario = app.buttons["T08: Đang ghi âm"]
        revealPreviewScenario(recordingScenario, in: app)
        recordingScenario.tap()
        XCTAssertTrue(app.staticTexts["Đã áp dụng kịch bản: T08: Đang ghi âm."].waitForExistence(timeout: 8))
        app.buttons["Đóng"].tap()

        XCTAssertTrue(app.staticTexts["Đang ghi âm"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tạm dừng"].exists)
        XCTAssertTrue(app.buttons["Dừng"].exists)
        XCTAssertTrue(app.buttons["Gửi tin nhắn thoại"].exists)

        app.buttons["preview_control_pill"].tap()
        let playbackScenario = app.buttons["T08: Nghe lại tại giây 5"]
        revealPreviewScenario(playbackScenario, in: app)
        playbackScenario.tap()
        XCTAssertTrue(app.staticTexts["Đã áp dụng kịch bản: T08: Nghe lại tại giây 5."].waitForExistence(timeout: 8))
        app.buttons["Đóng"].tap()

        XCTAssertTrue(app.staticTexts["Nghe lại bản ghi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["0:05 / 0:12"].exists)
        XCTAssertTrue(app.buttons["Tạm dừng"].exists)
        XCTAssertTrue(app.buttons["Gửi tin nhắn thoại"].exists)
    }

    @MainActor
    private func revealPreviewScenario(_ scenario: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<18 where !scenario.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(scenario.isHittable, "Preview scenario should be reachable in the control panel.")
    }

    @MainActor
    func testM05UsTabFiveRowsAndSubScreens() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots"]
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        tabBar.buttons["Hai đứa"].tap()
        settle(0.7)

        for rowLabel in ["Album ảnh", "Nhật ký", "Thư", "Lịch chung", "Góc vui"] {
            XCTAssertTrue(
                app.staticTexts[rowLabel].waitForExistence(timeout: 4),
                "V6 Hai đứa row '\(rowLabel)' must be visible."
            )
        }

        // M06 Album ảnh
        app.staticTexts["Album ảnh"].tap()
        settle(0.8)
        attachScreenshot(name: "V6-M06-Album")
        tapBack(in: app)

        // M10 Nhật ký
        app.staticTexts["Nhật ký"].tap()
        settle(0.8)
        attachScreenshot(name: "V6-M10-Journal")
        tapBack(in: app)

        // M08 Thư & Editorial Letter Reader
        app.staticTexts["Thư"].tap()
        settle(0.8)
        attachScreenshot(name: "V6-M08-Letters")
        let loveLetterRow = app.staticTexts["Cảm ơn anh vì những buổi chiều thật yên"]
        if loveLetterRow.waitForExistence(timeout: 3) {
            loveLetterRow.tap()
            settle(0.8)
            attachScreenshot(name: "V6-M08-LetterReader")
            let closeSheet = app.buttons["Đóng"]
            if closeSheet.waitForExistence(timeout: 3) { closeSheet.tap() }
            settle(0.4)
        }
        tapBack(in: app)

        // M09 Widget Settings via gear icon
        let gearBtn = app.buttons["Cài đặt"]
        XCTAssertTrue(gearBtn.waitForExistence(timeout: 4))
        gearBtn.tap()
        settle(0.6)
        let widgetRow = app.staticTexts["Widget & Thông báo"]
        if widgetRow.waitForExistence(timeout: 3) {
            widgetRow.tap()
            settle(0.8)
            attachScreenshot(name: "V6-M09-WidgetSettings")
            tapBack(in: app)
        }
        tapBack(in: app)

        // Góc vui -> F01 4 tính năng (không còn Phòng chung / Thú cưng / Cây tình yêu)
        app.staticTexts["Góc vui"].tap()
        settle(0.6)
        XCTAssertFalse(app.staticTexts["Phòng chung"].exists)
        XCTAssertFalse(app.staticTexts["Thú cưng"].exists)
        XCTAssertFalse(app.staticTexts["Cây tình yêu"].exists)
        if app.staticTexts["Câu hỏi hôm nay"].waitForExistence(timeout: 4) {
            app.staticTexts["Câu hỏi hôm nay"].tap()
            settle(0.8)
            attachScreenshot(name: "V6-M11-DailyQuestion")
            tapBack(in: app)
        }
        if app.staticTexts["Trò chơi hai người"].waitForExistence(timeout: 4) {
            app.staticTexts["Trò chơi hai người"].tap()
            settle(0.8)
            attachScreenshot(name: "V6-G01-MiniGames")
            tapBack(in: app)
        }
    }

    @MainActor
    func testPV03RoleSwitchAndDarkMode() throws {
        let app = XCUIApplication()
        app.launch()

        let previewPill = app.buttons["preview_control_pill"]
        XCTAssertTrue(previewPill.waitForExistence(timeout: 10), "Preview control pill must appear on normal launch.")
        previewPill.tap()

        let darkToggle = app.switches["preview_dark_mode_toggle"].firstMatch
        XCTAssertTrue(darkToggle.waitForExistence(timeout: 4))
        tapSwitchControl(darkToggle)

        let hideToggle = app.switches["preview_hide_chrome_toggle"].firstMatch
        XCTAssertTrue(hideToggle.waitForExistence(timeout: 4))
        tapSwitchControl(hideToggle)

        let binhSegment = app.buttons["Bình (B)"]
        XCTAssertTrue(binhSegment.waitForExistence(timeout: 4))
        binhSegment.tap()

        let closeButton = app.buttons["Đóng"]
        if closeButton.exists { closeButton.tap() }
        settle(1.0)
        attachScreenshot(name: "V6-M01-Home-Dark-Binh")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDynamicTypeLargeTextRemainsAccessible() throws {
        let app = XCUIApplication()
        app.launchArguments += ["--clean-screenshots", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityLarge"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        settle(0.8)
        attachScreenshot(name: "V6-DynamicType-AccessibilityLarge")
    }

    private func tapSwitchControl(_ element: XCUIElement) {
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
