import XCTest

/// Temporary: where the bar's buttons are on a folding iPhone, and whether they work.
final class DuoTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.sportsscores.app")
    func say(_ s: String) { print("DUO " + s) }
    func bars(_ name: String) {
        say("== \(name), window \(app.windows.firstMatch.frame)")
        for b in app.buttons.allElementsBoundByIndex.prefix(120) where b.frame.midX > 382 || b.frame.minY > 580 || b.identifier == "BackButton" || b.frame.minY < 82 {
            say("button '\(b.label)' id '\(b.identifier)' value '\(b.value as? String ?? "")' \(b.frame) selected \(b.isSelected) hittable \(b.isHittable)")
        }
        // Anything of the app's own under the side bar.
        for t in app.staticTexts.allElementsBoundByIndex.prefix(80) where t.frame.maxX > 384 && t.frame.maxY > 0 && t.frame.minY < 678 { say("text over there '\(t.label.prefix(60))' \(t.frame)") }
    }
    func back(to title: String) {
        let b = app.buttons.matching(identifier: "BackButton").firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 5), "no Back")
        guard b.exists else { return }
        say("Back is labelled '\(b.label)'"); b.tap(); sleep(2)
        let there = app.navigationBars[title].waitForExistence(timeout: 5)
        say("Back went to \(title): \(there)"); XCTAssertTrue(there)
    }
    func open(_ start: String) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch.tap(); sleep(8) }
    func testBars() {
        continueAfterFailure = true
        app.launch(); sleep(12); bars("home")
        open("Live Scores"); bars("Live Scores")
        app.swipeUp(); sleep(1); bars("Live Scores, scrolled"); back(to: "Sports Scores")
        open("NFL"); bars("NFL")
        let game = app.buttons.matching(NSPredicate(format: "label CONTAINS ' at '")).firstMatch
        if game.exists { game.tap(); sleep(8); bars("Game Details"); back(to: "NFL Football") }
        for tab in ["The Bench", "Settings", "Scores"] {
            let b = app.buttons[tab].firstMatch
            say("tab \(tab): \(b.exists) \(b.exists ? "\(b.frame)" : "")"); if b.exists { b.tap(); sleep(3) }
            bars("after \(tab)")
        }
    }
}
