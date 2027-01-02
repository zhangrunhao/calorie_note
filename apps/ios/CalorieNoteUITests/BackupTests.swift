import XCTest

@MainActor
final class BackupTests: XCTestCase {
    func testOldUploadPreferenceKeepsManualBackupAvailable() {
        continueAfterFailure = false
        let run = UUID()
        let app = TestApp.launch(id: run)
        defer { app.terminate() }
        app.terminate()
        app.launchArguments += ["-backup.autoUpload.\(run.uuidString)", "YES"]
        app.launch()
        TestApp.openSettings(in: app)
        XCTAssertTrue(app.switches["sleep.show"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.switches["backup.autoUpload"].firstMatch.exists)
        XCTAssertFalse(app.switches["自动上传"].firstMatch.exists)
        app.buttons["privacy.open"].tap()
        XCTAssertTrue(app.navigationBars["隐私政策"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["你的账本保存在本机"].exists)
        app.navigationBars["隐私政策"].buttons.firstMatch.tap()
        TestApp.returnHome(in: app)
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        XCTAssertTrue(app.buttons["data.backup"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["data.restore"].exists)
    }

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
