import XCTest

@MainActor
final class ReviewTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testBothReviewEntrances() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        let menu = app.buttons["ledger.more"]
        app.buttons["day.date"].tap()
        app.buttons["calendar.2026-12-01"].tap()
        menu.tap()
        let data = app.buttons["数据管理"]
        XCTAssertTrue(data.waitForExistence(timeout: 4))
        data.tap()
        app.buttons["data.review"].tap()
        XCTAssertTrue(app.staticTexts["体重记录"].waitForExistence(timeout: 4))
        checkPreview("2026-12-07_2026-12-13", in: app)
        app.buttons["stats.back"].tap()
        app.buttons["stats.back"].tap()
        XCTAssertEqual(app.buttons["day.date"].value as? String, "2026-12-01")
        menu.tap()
        app.buttons["热量统计"].tap()
        app.buttons["stats.toggle"].tap()
        app.buttons["stats.row.2026-12-07"].tap()
        checkPreview("2026-12-07_2026-12-13", in: app)
        app.buttons["stats.back"].tap()
        app.buttons["月"].tap()
        app.buttons["stats.row.2026-11-01"].tap()
        checkPreview("2026-11-01_2026-11-30", in: app)
    }

    func testInvalidRangeAndReturnToLastWeek() {
        let app = TestApp.launch(id: UUID())
        defer { app.terminate() }
        app.buttons["ledger.more"].tap()
        app.buttons["数据管理"].tap()
        app.buttons["data.review"].tap()
        let date = app.datePickers["review.from"]
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        date.tap()
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '12月14日'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 4))
        next.tap()
        if app.buttons["PopoverDismissRegion"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
        }
        XCTAssertTrue(app.staticTexts["结束日期不能早于开始日期。"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["review.save"].isEnabled)
        XCTAssertFalse(app.buttons["review.preview"].isEnabled)
        app.buttons["review.lastWeek"].tap()
        checkPreview("2026-12-07_2026-12-13", in: app)
    }

    private func checkPreview(_ range: String, in app: XCUIApplication) {
        let preview = app.buttons["review.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["review.save"].exists)
        preview.tap()
        let name = app.staticTexts["review.filename"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.label, "calorie-note-review_\(range).json")
        XCTAssertTrue(app.buttons["review.preview.save"].isHittable)
        app.buttons["review.close"].tap()
    }
}
