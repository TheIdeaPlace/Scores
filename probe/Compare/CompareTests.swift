import UIKit
import Vision
import XCTest

/// Temporary: walks the main screens of an installed Scores build and records what's on each.
final class CompareTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.sportsscores.app")
    var out = URL(fileURLWithPath: "/tmp/compare")
    var step = 0

    override func setUp() {
        continueAfterFailure = true
        out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["COMPARE_OUT"] ?? "/tmp/compare")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        app.launchArguments = ["-cflEnabled", "YES"]
    }

    func say(_ s: String) { print("CMP " + s.replacingOccurrences(of: "\n", with: "\nCMP ")) }

    func record(_ name: String) {
        sleep(2)
        step += 1
        let shot = XCUIScreen.main.screenshot()
        let file = String(format: "%02d-%@", step, name)
        try? shot.pngRepresentation.write(to: out.appendingPathComponent(file + ".png"))
        var lines: [String] = []
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        if let cg = shot.image.cgImage { try? VNImageRequestHandler(cgImage: cg).perform([request]) }
        let size = shot.image.size
        for r in (request.results ?? []).sorted(by: { $0.boundingBox.maxY > $1.boundingBox.maxY }) {
            let b = r.boundingBox
            lines.append("TEXT|\(r.topCandidates(1).first?.string ?? "")|\(Int(b.minX * size.width)),\(Int((1 - b.maxY) * size.height)),\(Int(b.width * size.width)),\(Int(b.height * size.height))")
        }
        lines.append(contentsOf: app.debugDescription.split(separator: "\n").map { "TREE|" + $0.trimmingCharacters(in: .whitespaces) })
        try? app.performAccessibilityAudit(for: .all) { issue in
            lines.append("AUDIT|\(issue.compactDescription)|\(issue.element?.label.prefix(80) ?? "-")")
            return true
        }
        try? lines.joined(separator: "\n").write(to: out.appendingPathComponent(file + ".txt"), atomically: true, encoding: .utf8)
        say("SCREEN \(file) \(Int(size.width))x\(Int(size.height)) lines \(lines.count)")
    }

    @discardableResult
    func tap(_ start: String, swipes: Int = 4) -> Bool {
        let p = NSPredicate(format: "label BEGINSWITH[c] %@ AND (elementType == 9 OR elementType == 75 OR elementType == 58)", start)
        for i in 0...swipes {
            let e = app.descendants(matching: .any).matching(p).firstMatch
            if e.waitForExistence(timeout: i == 0 ? 12 : 1), e.isHittable { e.tap(); return true }
            app.swipeUp()
        }
        say("NOT FOUND \(start)")
        return false
    }

    func back() {
        let button = app.navigationBars.buttons.firstMatch
        if button.waitForExistence(timeout: 3), button.isHittable { button.tap(); sleep(1); return }
        say("NO BACK BUTTON at step \(step), scrolled as it was")
        for line in app.debugDescription.split(separator: "\n").prefix(45) { say("  " + line) }
        app.swipeDown(); app.swipeDown(); sleep(1)
        if button.waitForExistence(timeout: 3), button.isHittable { say("back button after scrolling up"); button.tap(); sleep(1); return }
        say("still none; starting the app again")
        app.terminate(); app.launch(); sleep(6)
    }

    func testWalk() {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 40))
        XCTAssertTrue(app.navigationBars["Sports Scores"].waitForExistence(timeout: 30))
        sleep(12)
        record("home")
        app.swipeUp(); record("home-lower"); app.swipeDown(); app.swipeDown()
        if tap("Live Scores") { sleep(10); record("live-scores"); app.swipeUp(); record("live-scores-lower"); back() }
        app.swipeDown(); app.swipeDown()
        if tap("NFL") {
            sleep(8); record("nfl-scores")
            for section in ["Standings", "Stats", "News"] where app.segmentedControls.buttons[section].exists {
                app.segmentedControls.buttons[section].tap(); sleep(8); record("nfl-" + section.lowercased())
            }
            if app.segmentedControls.buttons["Scores"].exists { app.segmentedControls.buttons["Scores"].tap(); sleep(4) }
            let game = app.buttons.matching(NSPredicate(format: "label CONTAINS ' at ' OR label CONTAINS ' vs' OR label CONTAINS 'Final'")).firstMatch
            if game.waitForExistence(timeout: 5), game.isHittable { game.tap(); sleep(8); record("game-details"); back() } else { say("no game row") }
            back()
        }
        for tab in ["The Bench", "Settings"] {
            // On an iPad the tabs are at the top and aren't in a tab bar element.
            let button = app.buttons[tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), tab)
            button.tap(); sleep(3)
            record(tab == "Settings" ? "settings" : "bench")
            app.swipeUp(); record(tab == "Settings" ? "settings-lower" : "bench-lower"); app.swipeDown(); app.swipeDown()
            if tab == "The Bench", tap("NFL Football Field") { sleep(4); record("football-field"); back() }
            if tab == "Settings", tap("User Guide", swipes: 8) { sleep(3); record("user-guide") }
        }
    }
}
