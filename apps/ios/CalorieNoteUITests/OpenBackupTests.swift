import XCTest

@MainActor
final class OpenBackupTests: XCTestCase {
    func testAutoUploadPersistsAcrossLaunches() {
        continueAfterFailure = false
        let run = UUID()
        for (expected, change) in [(false, true), (true, true), (false, false)] {
            let app = TestApp.launch(id: run)
            defer { app.terminate() }
            TestApp.openSettings(in: app)
            let toggle = app.switches["backup.autoUpload"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 4))
            XCTAssertTrue(toggle.isHittable)
            XCTAssertEqual(toggle.label, "自动上传")
            XCTAssertGreaterThanOrEqual(toggle.frame.minY, app.switches["sleep.show"].firstMatch.frame.maxY)
            XCTAssertEqual(toggle.value as? String, expected ? "1" : "0")
            if change {
                toggle.tap()
                XCTAssertEqual(toggle.value as? String, expected ? "0" : "1")
            }
        }
    }
}
