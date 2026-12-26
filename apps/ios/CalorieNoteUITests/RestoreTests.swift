import XCTest

@MainActor
final class RestoreTests: XCTestCase {
    func testNewLedgerHasNoRollback() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "样本", kcal: "100")
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        let restore = app.buttons["data.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["2026-12-18"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["1 笔"].exists)
        restore.tap()
        XCTAssertTrue(app.buttons["restore.file"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["导入"].exists)
        XCTAssertFalse(app.buttons["restore.rollback"].exists)
        XCTAssertFalse(app.buttons["restore.apply"].exists)
        app.buttons["stats.back"].tap()
        XCTAssertTrue(app.buttons["data.backup"].waitForExistence(timeout: 3))
    }

    func testFutureBackupStaysOnImport() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID(), restoreFixture: "future")
        defer { app.terminate() }
        openImport(in: app)
        let failure = app.staticTexts["restore.failure"]
        for _ in 0..<2 {
            app.buttons["restore.file"].tap()
            XCTAssertTrue(failure.waitForExistence(timeout: 4))
            XCTAssertEqual(failure.label, "此备份由更高版本的 App 创建，请更新 App 后重试。")
            XCTAssertFalse(app.buttons["restore.apply"].exists)
            XCTAssertTrue(app.buttons["restore.file"].isHittable)
        }
    }

    func testOnlyNightWarnsBeforeOverwrite() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID(), restoreFixture: "onlyNight")
        defer { app.terminate() }
        TestApp.addFood(in: app, name: "样本", kcal: "100")
        openImport(in: app)
        app.buttons["restore.file"].tap()
        XCTAssertTrue(app.staticTexts["restore.legacy"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["restore.empty"].exists)
        app.buttons["restore.apply"].tap()
        let alert = app.alerts.firstMatch
        alert.buttons.matching(identifier: "restore.cancel").firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["restore.apply"].waitForExistence(timeout: 4))
        app.buttons["stats.back"].tap()
        XCTAssertTrue(app.buttons["restore.file"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["restore.rollback"].exists)
        app.buttons["stats.back"].tap()
        XCTAssertTrue(app.staticTexts["1 笔"].waitForExistence(timeout: 4))
    }

    private func openImport(in app: XCUIApplication) {
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        app.buttons["data.restore"].tap()
        XCTAssertTrue(app.buttons["restore.file"].waitForExistence(timeout: 4))
    }
}
