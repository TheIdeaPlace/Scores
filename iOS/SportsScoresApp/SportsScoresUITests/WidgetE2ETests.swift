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
        for line in springboard.debugDescription.split(separator: "\n") where line.contains("Bay") || line.contains("Bucks") || line.contains("Badgers") || line.contains("Wild") || line.contains("Sports Scores") || line.contains("avorite") || line.contains("scores, as of") || line.contains("Update scores") || line.contains(" at ") {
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

    var heading: XCUIElement { springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'scores, as of'")).firstMatch }

    /// Home pages in turn until something is there to touch.
    func find(_ what: String, _ element: () -> XCUIElement) -> XCUIElement? {
        XCUIDevice.shared.press(.home); sleep(2)
        XCUIDevice.shared.press(.home); sleep(2)
        for _ in 0..<5 {
            let e = element()
            if e.exists && e.isHittable { return e }
            springboard.swipeLeft(); sleep(2)
        }
        say("not on any page: \(what)")
        return nil
    }

    func test4PlaceLeague() {
        let running = app(); running.launch(); sleep(4)
        for swipes in [5, 4, 3] { add(sizeSwipes: swipes) }   // large, medium, small
        sleep(10)
        XCUIDevice.shared.press(.home); sleep(2)
        XCUIDevice.shared.press(.home); sleep(2)
        for page in 1...4 { widgets("league page \(page)"); read("league page \(page)"); springboard.swipeLeft(); sleep(2) }
    }

    func games() -> XCUIElementQuery {
        springboard.buttons.matching(NSPredicate(format: "label CONTAINS ' at ' AND (label CONTAINS 'Final' OR label CONTAINS 'Live' OR label CONTAINS 'day at' OR label CONTAINS 'omorrow at' OR label CONTAINS 'time not set')"))
    }

    func test5UpdateAndOpenGame() {
        let running = app(); running.launch(); sleep(3)
        guard let update = find("Update scores", { self.springboard.buttons["Update scores"].firstMatch }) else { return XCTFail("no Update scores") }
        say("before: \(heading.label)")
        sleep(61)
        update.tap()
        var after = heading.label
        for _ in 0..<15 { sleep(1); after = heading.label }
        say("after: \(after)")
        XCTAssertFalse(XCUIApplication().state == .runningForeground, "Update opened the app")
        guard let game = find("a game", { self.games().allElementsBoundByIndex.first { $0.label.contains(". ") && !$0.label.contains("Last game") && !$0.label.contains("Next game") } ?? self.springboard.buttons["none"] }) else { widgets("no game"); return XCTFail("no game") }
        say("opening \(game.label)")
        game.tap()
        let app = XCUIApplication()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.navigationBars["Game Details"].waitForExistence(timeout: 15), "the game didn't open")
        sleep(6)
        for line in app.debugDescription.split(separator: "\n").filter({ $0.contains("label: ") }).prefix(25) { say("  APP " + line.trimmingCharacters(in: .whitespaces).prefix(220)) }
        app.buttons["Done"].tap(); sleep(2)
        XCTAssertFalse(app.navigationBars["Game Details"].exists, "Done didn't close it")
        XCUIDevice.shared.press(.home); sleep(2)
    }

    func test6ChooseLeague() {
        for (kind, league) in [("Update scores", "Premier League"), ("again", "NCAA Men's Basketball")] {
            XCUIDevice.shared.press(.home); sleep(2)
            XCUIDevice.shared.press(.home); sleep(2)
            let heads = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'scores, as of'")).allElementsBoundByIndex.filter { $0.isHittable }
            say("\(kind) headings: \(heads.map(\.label))")
            guard let head = kind == "again" ? heads.first : heads.last else { return XCTFail("no league widget") }
            head.press(forDuration: 1.6); sleep(2)
            if !tapFirst(["Edit Widget"], in: springboard) { say(springboard.debugDescription); return XCTFail("no Edit Widget") }
            sleep(3)
            let rows = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'NFL Football'"))
            say("waited: \(rows.firstMatch.waitForExistence(timeout: 12))")
            let row = rows.allElementsBoundByIndex.last
            say("row \(row?.label ?? "none") \(row?.frame ?? .zero)")
            row?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(3)
            say("list: \(springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'MLB Baseball'")).firstMatch.waitForExistence(timeout: 12))")
            let choice = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", league)).allElementsBoundByIndex.filter { $0.frame.height > 0 }
            say("choices \(choice.map { "\($0.elementType.rawValue) \($0.frame)" })")
            guard let one = choice.last else { say(springboard.debugDescription); return XCTFail("no \(league) in the list") }
            one.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap(); sleep(3)
            read("after choosing \(league)")
            // Beside the sheet, which closes it.
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap(); sleep(3)
            read("after closing")
            XCUIDevice.shared.press(.home); sleep(12)
            widgets("chosen \(league)")
            read("chosen \(league)")
            XCTAssertTrue(springboard.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", league + " scores")).firstMatch.exists, "\(league) isn't shown")
        }
    }

    func test7Read() {
        XCUIDevice.shared.press(.home); sleep(2)
        XCUIDevice.shared.press(.home); sleep(3)
        for page in 1...4 { widgets("page \(page)"); read("page \(page)"); springboard.swipeLeft(); sleep(2) }
    }
}
