import XCTest

@MainActor
final class UpgradeTests: XCTestCase {
    func testBackupRetry() {
        checkFailure("backup", message: "无法创建升级前备份，已停止升级。请检查可用空间后重试。", retry: true)
    }

    func testMigrationRetry() {
        checkFailure("migration", message: "数据库升级失败，原数据已保留，请重试。", retry: true)
    }

    func testUntaggedReason() {
        checkFailure("untagged", message: "发现缺少晨晚标签的体重记录，升级已停止。原数据已保留，请先核对标签。", retry: false)
    }

    private func checkFailure(_ failure: String, message: String, retry: Bool) {
        let app = TestApp.launch(id: UUID(), upgradeFailure: failure)
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["无法打开本地记录"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[message].exists)
        XCTAssertFalse(app.buttons["food.open"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS '清空' OR label CONTAINS '跳过'"))
            .firstMatch.exists)
        let button = app.buttons["重试"]
        XCTAssertTrue(button.isHittable)
        if retry {
            button.tap()
            TestApp.waitForHome(in: app)
        }
    }
}
