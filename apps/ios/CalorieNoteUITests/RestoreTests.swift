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
}
