import UIKit
import Vision
import XCTest

/// Temporary: puts the real widgets on a simulated iPhone's Home Screen and says what's there.
final class WidgetE2ETests: XCTestCase {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = true }

    func say(_ text: String) { print("E2E " + text.replacingOccurrences(of: "\n", with: "\nE2E ")) }

    func app() -> XCUIApplication {
        let teams = #"[{"id":"9","sport":"NFL","displayName":"Green Bay Packers","abbreviation":"GB"},{"id":"15","sport":"NBA","displayName":"Milwaukee Bucks","abbreviation":"MIL"},{"id":"275","sport":"NCAAM","displayName":"Wisconsin Badgers","abbreviation":"WIS"},{"id":"16","sport":"NHL","displayName":"Minnesota Wild","abbreviation":"MIN"}]"#
        let hex = Data(teams.utf8).map { String(format: "%02x", $0) }.joined()
        let app = XCUIApplication()
        app.launchArguments = ["-favoriteTeams", "<\(hex)>"]
        return app
    }

    /// The words on the screen and where, in points.
    func read(_ label: String) {
        let image = XCUIScreen.main.screenshot().image
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image.cgImage!).perform([request])
        let size = image.size
        say("SCREEN \(label) \(size)")
        for found in (request.results ?? []).sorted(by: { $0.boundingBox.maxY > $1.boundingBox.maxY }) {
            let b = found.boundingBox
            say("  [\(found.topCandidates(1).first?.string ?? "")] \(Int(b.minX * size.width)),\(Int((1 - b.maxY) * size.height)) \(Int(b.width * size.width))x\(Int(b.height * size.height))")
        }
    }

    func widgets(_ label: String) {
        say("LABELS \(label)")
        for line in springboard.debugDescription.split(separator: "\n") where line.contains("Bay") || line.contains("Bucks") || line.contains("Badgers") || line.contains("Wild") || line.contains("Sports Scores") || line.contains("avorite") {
            say("  " + line.trimmingCharacters(in: .whitespaces))
        }
    }

    func tapFirst(_ names: [String], in app: XCUIApplication, wait: TimeInterval = 5) -> Bool {
        let end = Date().addingTimeInterval(wait)
        repeat {
            for name in names {
                let button = app.buttons.matching(NSPredicate(format: "label ==[c] %@", name)).firstMatch
                if button.exists && button.isHittable { button.tap(); say("tapped \(name)"); return true }
            }
            usleep(300_000)
        } while Date() < end
        say("NOT FOUND \(names)")
        return false
    }

    func add(sizeSwipes: Int) {
        XCUIDevice.shared.press(.home)
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
        sleep(1)
        if !tapFirst(["Edit"], in: springboard) { say(springboard.debugDescription) }
        if !tapFirst(["Add Widget"], in: springboard) { say(springboard.debugDescription) }
        sleep(3)
        let search = springboard.searchFields.firstMatch
        if search.waitForExistence(timeout: 10) {
            search.tap()
            search.typeText("Sports Scores")
            sleep(3)
        } else { say("no search field"); say(springboard.debugDescription) }
        let row = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Sports Scores Fast' AND elementType != 1 AND elementType != 2")).allElementsBoundByIndex.last(where: { $0.isHittable })
        if let row { say("row \(row.debugDescription.prefix(200))"); row.tap() } else { say("no row"); say(springboard.debugDescription) }
        sleep(3)
        widgets("gallery page 0")
        for page in 0..<sizeSwipes {
            springboard.swipeLeft()
            sleep(2)
            widgets("gallery page \(page + 1)")
        }
        read("gallery at \(sizeSwipes)")
        let add = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
        if add.waitForExistence(timeout: 5) { add.tap(); say("added") } else { say("no add button"); say(springboard.debugDescription) }
        sleep(2)
        if !tapFirst(["Done"], in: springboard) { XCUIDevice.shared.press(.home) }
        sleep(2)
    }

    func test1Place() {
        let app = app()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        sleep(4)
        for swipes in [1, 2] { add(sizeSwipes: swipes) }   // large, medium, small
        sleep(8)
        XCUIDevice.shared.press(.home)
        sleep(2)
        widgets("placed, page 1")
        read("placed, page 1")
        springboard.swipeLeft(); sleep(2)
        widgets("placed, page 2")
        read("placed, page 2")
    }

    func test2Read() {
        XCUIDevice.shared.press(.home)
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        widgets("page 1")
        read("page 1")
        springboard.swipeLeft(); sleep(2)
        read("page 2")
        springboard.swipeRight(); sleep(1)
    }

    func test3Open() {
        // The favorites given at launch are only this run's, so it has to be running already.
        let running = app()
        running.launch()
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(2)
        let team = springboard.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Milwaukee Bucks'")).firstMatch
        guard team.waitForExistence(timeout: 5) else { say("no Bucks to open"); widgets("open"); read("open"); return XCTFail("no Bucks") }
        say("opening \(team.label)")
        team.tap()
        let app = XCUIApplication()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.navigationBars["Milwaukee Bucks"].waitForExistence(timeout: 15), "the team didn't open")
        say("bars: \(app.navigationBars.allElementsBoundByIndex.map(\.identifier))")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Sports Scores"].waitForExistence(timeout: 5), "Done didn't close it")
        XCTAssertFalse(app.navigationBars["Milwaukee Bucks"].exists)
        XCUIDevice.shared.press(.home)
        sleep(3)
    }
}
