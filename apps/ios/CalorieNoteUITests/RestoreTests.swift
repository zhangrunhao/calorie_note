import XCTest

@MainActor
final class RestoreTests: XCTestCase {
    func testNewLedgerHasNoRollback() {
        continueAfterFailure = false
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        let restore = app.buttons["data.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 4))
        restore.tap()
        XCTAssertTrue(app.buttons["restore.file"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["restore.rollback"].exists)
        XCTAssertFalse(app.buttons["restore.apply"].exists)
        app.buttons["stats.back"].tap()
        XCTAssertTrue(app.buttons["data.backup"].waitForExistence(timeout: 3))
    }
}
