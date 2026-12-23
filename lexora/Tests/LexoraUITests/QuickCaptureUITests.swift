import XCTest

final class QuickCaptureUITests: XCTestCase {
    func testQuickSaveKeepsOriginalAndShowsItInLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        let addButton = app.buttons["add-entry"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let editor = app.textViews["quick-add-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("bank - river")
        let save = app.buttons["quick-save"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.alerts["Đã lưu vào thư viện"].waitForExistence(timeout: 5))
        app.alerts.buttons["Đóng"].tap()
        app.navigationBars.buttons["Đóng"].tap()

        XCTAssertTrue(app.staticTexts["bank"].waitForExistence(timeout: 5))
    }

    func testWhitespaceDoesNotEnableQuickSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
        app.buttons["add-entry"].tap()
        let editor = app.textViews["quick-add-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("   ")
        XCTAssertFalse(app.buttons["quick-save"].isEnabled)
    }

    func testEquivalentCaptureDoesNotCreateDuplicateLexeme() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()

        save("abandon - từ bỏ", in: app)
        save("abandon từ bỏ", in: app)

        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "abandon")).count, 1)
    }

    private func save(_ value: String, in app: XCUIApplication) {
        app.buttons["add-entry"].tap()
        let editor = app.textViews["quick-add-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(value)
        app.buttons["quick-save"].tap()
        let saved = app.alerts["Đã lưu vào thư viện"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.buttons["Đóng"].tap()
        app.navigationBars.buttons["Đóng"].tap()
    }
}
