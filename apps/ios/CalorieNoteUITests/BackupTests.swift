import XCTest

@MainActor
final class BackupTests: XCTestCase {
    func testBackupAvailableWithoutRecords() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        let backup = app.buttons["data.backup"]
        XCTAssertTrue(backup.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["暂无记录"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["data.review"].exists)
        backup.tap()
        XCTAssertTrue(app.staticTexts["已包含"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["暂无记录"].exists)
        XCTAssertTrue(app.staticTexts["明文 JSON，请妥善保管"].exists)
        XCTAssertTrue(app.buttons["backup.save"].isEnabled)
        app.buttons["stats.back"].tap()
        XCTAssertTrue(app.buttons["data.review"].waitForExistence(timeout: 3))
    }
}
