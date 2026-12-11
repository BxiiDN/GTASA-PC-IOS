import XCTest

/// Drives the real app in the iOS Simulator. Evidence produced here is
/// simulator evidence only; it says nothing about device GPU, thermals or touch.
final class LauncherUITests: XCTestCase {
    private var app: XCUIApplication!
    private var notes: [String] = []

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        let a = XCTAttachment(string: notes.joined(separator: "\n"))
        a.name = "notes-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func test1_LibraryAndBlockedTitle() {
        let gta = app.buttons["game-gtasa-pc"]
        XCTAssertTrue(gta.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["game-neondrift-fixture"].exists)
        shot("01-library")
        gta.tap()
        let play = app.buttons["play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertFalse(play.isEnabled, "GTA SA must not be playable without a translated module")
        notes.append("gtasa play enabled: \(play.isEnabled)")
        shot("02-gtasa-detail")
    }

    func test2_FixtureRunsTranslatedModule() {
        app.buttons["game-neondrift-fixture"].tap()
        let play = app.buttons["play"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.isEnabled)
        shot("03-fixture-detail")
        XCUIDevice.shared.orientation = .landscapeLeft
        play.tap()
        let fire = app.otherElements["fire"].exists ? app.otherElements["fire"] : app.images["fire"]
        sleep(2)
        if fire.exists { fire.press(forDuration: 6) } else { sleep(6) }
        let perf = app.staticTexts["perf"]
        let score = app.staticTexts["score"]
        notes.append("perf: \(perf.exists ? perf.label : "n/a")")
        notes.append("debug: \(perf.exists ? (perf.value as? String ?? "") : "n/a")")
        notes.append("touch controls present: \(app.buttons["pause"].exists)")
        notes.append("score after 8 s: \(score.exists ? score.label : "n/a")")
        XCTAssertFalse(app.staticTexts["fault"].exists, "translated module raised a guest fault")
        XCTAssertFalse(app.otherElements["fault"].exists)
        shot("04-fixture-gameplay")
        if app.buttons["pause"].exists {
            app.buttons["pause"].tap()
        } else {
            // touch overlay hidden (gamepad reported); open the pause menu the way a pad would not be possible here
            XCTFail("touch controls missing: \(perf.exists ? (perf.value as? String ?? "") : "")")
        }
        XCTAssertTrue(app.buttons["quit"].waitForExistence(timeout: 5))
        shot("05-pause-menu")
        app.buttons["quit"].tap()
        XCUIDevice.shared.orientation = .portrait
    }

    func test3_SettingsAndLogs() {
        app.tabBars.buttons.element(boundBy: 1).tap()
        sleep(1)
        shot("06-settings")
        app.tabBars.buttons.element(boundBy: 2).tap()
        sleep(1)
        shot("07-logs")
    }
}
