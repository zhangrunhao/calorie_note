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
        XCTAssertTrue(app.staticTexts["本机饮食记录"].exists)
        XCTAssertTrue(app.staticTexts["0 笔"].exists)
        XCTAssertEqual(app.scrollViews.buttons.count, 2)
        XCTAssertTrue(backup.label.hasPrefix("导出"))
        XCTAssertTrue(app.buttons["data.restore"].label.hasPrefix("导入"))
        XCTAssertFalse(app.buttons["data.review"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '复盘'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["restore.rollback"].exists)
        backup.tap()
        XCTAssertTrue(app.staticTexts["已包含"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["导出"].exists)
        XCTAssertTrue(app.staticTexts["暂无记录"].exists)
        XCTAssertTrue(app.staticTexts["明文 JSON，请妥善保管"].exists)
        XCTAssertTrue(app.buttons["backup.save"].isEnabled)
        app.buttons["stats.back"].tap()
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
    }
}
