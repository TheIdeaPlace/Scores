//
//  FavoriteWidgetTests.swift
//  SportsScoresTests
//
//  The favorite teams widget: which game it shows, what VoiceOver says, when it asks ESPN
//  again, and, drawn at each size and read back, whether any of its text is cut off.
//

import SwiftUI
import Vision
import XCTest
@testable import SportsScores

private let packers = FavoriteTeam(id: "9", sport: .nfl, displayName: "Green Bay Packers", abbreviation: "GB",
                                   color: nil, logoURLString: nil)
private let warriors = FavoriteTeam(id: "9", sport: .nba, displayName: "Golden State Warriors", abbreviation: "GS",
                                    color: nil, logoURLString: nil)
private let badgers = FavoriteTeam(id: "275", sport: .ncaam, displayName: "Wisconsin Badgers", abbreviation: "WIS",
                                   color: nil, logoURLString: nil)

/// A Sunday, in the phone's own time zone, since that's what the words go by.
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

/// iOS writes a time with a narrow space before AM and PM.
private func plainSpaces(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ")
}

private typealias GameInfo = FavoriteSnapshot.GameInfo

private func snapshot(_ team: FavoriteTeam = packers, fetched: Date, live: GameInfo? = nil,
                      last: GameInfo? = nil, next: GameInfo? = nil) -> FavoriteSnapshot {
    var made = FavoriteSnapshot(failedFor: team, now: fetched)
    made.updateFailed = false
    made.live = live
    made.last = last
    made.next = next
    return made
}

private let atBears = GameInfo(date: at(25, 12), opponent: "Chicago Bears", abbreviation: "CHI", isAway: true, score: (19, 21))
private let atVikings = GameInfo(date: at(28, 12), opponent: "Minnesota Vikings", abbreviation: "MIN", isAway: true)

private func liveGame(_ mine: Int, _ theirs: Int) -> GameInfo {
    GameInfo(date: at(27, 12), opponent: "Chicago Bears", abbreviation: "CHI", isAway: false,
             score: (mine, theirs), status: "5:12 - 3rd Quarter")
}

final class FavoriteWordsTests: XCTestCase {

    private func spoken(_ snapshot: FavoriteSnapshot, _ now: Date) -> String {
        plainSpaces(FavoriteWords(snapshot: snapshot, now: now).spoken)
    }

    private func lines(_ snapshot: FavoriteSnapshot, _ now: Date) -> [String] {
        FavoriteWords(snapshot: snapshot, now: now).lines.map(plainSpaces)
    }

    private func line(_ snapshot: FavoriteSnapshot, _ now: Date) -> String {
        plainSpaces(FavoriteWords(snapshot: snapshot, now: now).line)
    }

    func testLastAndNext() {
        let known = snapshot(fetched: at(27, 9), last: atBears, next: atVikings)
        XCTAssertEqual(spoken(known, at(27, 9)),
                       "Green Bay Packers. Last game, lost 19 to 21 at Chicago Bears, Friday. "
                       + "Next game at Minnesota Vikings, tomorrow at 12:00 PM.")
        XCTAssertEqual(lines(known, at(27, 9)), ["Last: L @ CHI 19-21, Fri", "Next: @ MIN, Tomorrow 12:00 PM"])
        XCTAssertEqual(line(known, at(27, 9)), "Next: @ MIN, Tomorrow 12:00 PM")
        // The same answer, drawn for after midnight.
        XCTAssertEqual(lines(known, at(28, 0, 1))[1], "Next: @ MIN, Today 12:00 PM")
    }

    func testAResultComesFirstUntilTheNextDay() {
        let known = snapshot(fetched: at(25, 16), last: atBears, next: atVikings)
        XCTAssertEqual(line(known, at(25, 16)), "Last: L @ CHI 19-21, Today")
        XCTAssertEqual(line(known, at(26, 9)), "Next: @ MIN, Mon 12:00 PM")
    }

    func testLive() {
        for (mine, theirs, words) in [(17, 14, "leading"), (14, 17, "trailing"), (14, 14, "tied with")] {
            let known = snapshot(fetched: at(27, 14, 40), live: liveGame(mine, theirs), last: atBears, next: atVikings)
            XCTAssertEqual(spoken(known, at(27, 14, 40)),
                           "Green Bay Packers. Live now, \(words) Chicago Bears \(mine) to \(theirs), "
                           + "5:12, 3rd Quarter, as of 2:40 PM.")
            XCTAssertEqual(lines(known, at(27, 14, 40)), ["Live: vs CHI \(mine)-\(theirs)", "5:12 - 3rd Quarter"])
        }
    }

    /// iOS may not let the widget update for hours, and it mustn't go on saying "live now".
    func testAnOldLiveScoreIsWhatItWas() {
        let known = snapshot(fetched: at(27, 14, 40), live: liveGame(17, 14))
        XCTAssertEqual(spoken(known, at(27, 15, 30)),
                       "Green Bay Packers. At 2:40 PM they were leading Chicago Bears 17 to 14, 5:12, 3rd Quarter.")
        XCTAssertEqual(lines(known, at(27, 15, 30))[0], "2:40 PM: vs CHI 17-14")
        XCTAssertEqual(spoken(known, at(28, 8)),
                       "Green Bay Packers. At 2:40 PM yesterday they were leading Chicago Bears 17 to 14, 5:12, 3rd Quarter.")
        XCTAssertEqual(lines(known, at(28, 8))[0], "Yesterday 2:40 PM: vs CHI 17-14")
    }

    func testLiveWithNoScoreYet() {
        let game = GameInfo(date: at(27, 12), opponent: "Chicago Bears", abbreviation: "CHI", isAway: false, status: "Delayed")
        XCTAssertEqual(spoken(snapshot(fetched: at(27, 12, 5), live: game), at(27, 12, 5)),
                       "Green Bay Packers. Live now, playing Chicago Bears, Delayed, as of 12:05 PM.")
    }

    func testAGamePastItsStart() {
        let known = snapshot(fetched: at(28, 11), last: atBears, next: atVikings)
        XCTAssertEqual(spoken(known, at(28, 12)), "Green Bay Packers. Due to start at 12:00 PM, at Minnesota Vikings.")
        XCTAssertEqual(lines(known, at(28, 12)), ["Due to start: @ MIN, 12:00 PM"])
        // Hours later with no update it has been played, and isn't next.
        XCTAssertEqual(lines(known, at(28, 17)), ["Last: L @ CHI 19-21, Fri"])
    }

    func testNoTimeSetAndNotes() {
        let bowl = GameInfo(date: at(31, 12), opponent: "Duke Blue Devils", abbreviation: "DUKE", isAway: false,
                            label: "Holiday Classic", timeIsKnown: false)
        let known = snapshot(badgers, fetched: at(20, 9), next: bowl)
        XCTAssertEqual(spoken(known, at(20, 9)),
                       "Wisconsin Badgers, NCAA Men's Basketball. Next game against Duke Blue Devils, "
                       + "Thursday, December 31, time not set, Holiday Classic.")
        XCTAssertEqual(lines(known, at(20, 9)), ["Next: vs DUKE, Dec 31"])
        XCTAssertEqual(FavoriteWords(snapshot: known, now: at(20, 9)).name, "Wisconsin Badgers, NCAAM")
    }

    func testNothingToShow() {
        XCTAssertEqual(spoken(snapshot(fetched: at(27, 9)), at(27, 9)), "Green Bay Packers. No games scheduled.")
        XCTAssertEqual(spoken(FavoriteSnapshot(failedFor: packers, now: at(27, 9)), at(27, 9)),
                       "Green Bay Packers. Can't get games right now.")
    }

    func testOldNewsSaysSo() {
        var known = snapshot(fetched: at(27, 9), last: atBears)
        XCTAssertNil(FavoriteWords(snapshot: known, now: at(27, 10)).notUpdated)
        known.updateFailed = true
        XCTAssertEqual(spoken(known, at(27, 10)),
                       "Green Bay Packers. Last game, lost 19 to 21 at Chicago Bears, Friday. Not updated since 9:00 AM.")
        known.updateFailed = false
        XCTAssertEqual(FavoriteWords(snapshot: known, now: at(28, 9)).notUpdated.map(plainSpaces),
                       "Not updated since Yesterday 9:00 AM")
        XCTAssertTrue(spoken(known, at(28, 9)).hasSuffix("Friday. Not updated since 9:00 AM yesterday."))
    }
}

final class FavoriteSnapshotTests: XCTestCase {

    private func schedule(_ fixture: String) throws -> [ScheduleGame] {
        let events = try JSONDecoder().decode(TeamScheduleAPIResponse.self, from: Fixtures.data(fixture)).events
        return TeamScheduleQueries.merged([events.compactMap { $0.toScheduleGame() }])
    }

    private let alabama = FavoriteTeam(id: "333", sport: .ncaaf, displayName: "Alabama Crimson Tide", abbreviation: "ALA",
                                       color: nil, logoURLString: nil)

    private func status(_ state: String, _ detail: String, _ name: String) -> Game.GameStatus {
        Game.GameStatus(state: state, detail: detail, period: 3, clock: "2:44", name: name)
    }

    /// Alabama at LSU while it was played: ESPN's schedule has the game with no score.
    private func liveSchedule() throws -> (games: [ScheduleGame], playing: ScheduleGame, now: Date) {
        let games = try schedule("schedule_NCAAF_333_live.json")
        let playing = try XCTUnwrap(games.first(where: \.isInProgress))
        return (games, playing, playing.date.addingTimeInterval(7200))
    }

    private func scoreboard(_ game: ScheduleGame, away: Int, home: Int, status: Game.GameStatus) -> Game {
        func team(_ side: ScheduleGame.ScheduleTeam, _ score: Int) -> Game.Team {
            Game.Team(id: side.id, name: side.displayName, abbreviation: side.abbreviation,
                      displayName: side.displayName, score: score, record: nil, logo: nil)
        }
        return Game(id: game.id, name: game.name, shortName: "", date: game.date, status: status,
                    homeTeam: team(game.homeTeam, home), awayTeam: team(game.awayTeam, away),
                    venue: nil, broadcasts: [], situation: nil, seasonType: 2)
    }

    func testALiveGameTakesItsScoreFromTheScoreboard() throws {
        let (games, playing, now) = try liveSchedule()
        let board = scoreboard(playing, away: 10, home: 12, status: status("in", "2:44 - 3rd Quarter", "STATUS_IN_PROGRESS"))
        let made = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: board, now: now)
        let live = try XCTUnwrap(made.live)
        XCTAssertEqual([live.teamScore, live.opponentScore], playing.homeTeam.id == "333" ? [12, 10] : [10, 12])
        XCTAssertEqual(live.status, "2:44 - 3rd Quarter")
        XCTAssertNotNil(made.last)
        XCTAssertNotNil(made.next)
    }

    func testALiveGameWithNoScoreboardIsStillLive() throws {
        let (games, _, now) = try liveSchedule()
        let made = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: nil, now: now)
        XCTAssertNotNil(made.live)
        XCTAssertNil(made.live?.teamScore)
    }

    func testAGameThatJustEndedIsTheLastOne() throws {
        let (games, playing, now) = try liveSchedule()
        let board = scoreboard(playing, away: 20, home: 12, status: status("post", "Final", "STATUS_FINAL"))
        let made = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: board, now: now)
        XCTAssertNil(made.live)
        XCTAssertEqual(made.last?.date, playing.date)
        XCTAssertNil(made.last?.status)
    }

    func testASuspendedGameIsNotAResult() throws {
        let (games, playing, now) = try liveSchedule()
        let board = scoreboard(playing, away: 10, home: 12, status: status("post", "Suspended", "STATUS_SUSPENDED"))
        let made = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: board, now: now)
        XCTAssertEqual(made.live?.date, playing.date)
        XCTAssertNotEqual(made.last?.date, playing.date)
    }

    /// Past its start and not begun, it's neither live nor ahead, which is all the schedule knows.
    func testALateStartIsStillTheNextGame() throws {
        let games = try schedule("schedule_NCAAF_333_live.json").filter { !$0.isInProgress }
        let upcoming = try XCTUnwrap(games.first { !$0.isCompleted && $0.timeIsKnown })
        let late = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: nil, now: upcoming.date.addingTimeInterval(1200))
        XCTAssertEqual(late.next?.date, upcoming.date)
        let muchLater = FavoriteSnapshot(team: alabama, schedule: games, scoreboard: nil,
                                         now: upcoming.date.addingTimeInterval(FavoriteSnapshot.lateStart + 60))
        XCTAssertNotEqual(muchLater.next?.date, upcoming.date)
    }

    /// A single event from the scoreboard is the same thing as one in its list.
    func testOneScoreboardGameReads() async throws {
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.data("scoreboard_NFL_202611.json")) as? [String: Any])
        let event = try XCTUnwrap((list["events"] as? [[String: Any]])?.first)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OneEventESPN.self]
        OneEventESPN.body = try JSONSerialization.data(withJSONObject: event)
        let service = ESPNAPIService(session: URLSession(configuration: config))
        let id = try XCTUnwrap(event["id"] as? String)
        let game = try await service.fetchScoreboardGame(id: id, sport: .nfl)
        XCTAssertEqual(game.id, id)
        XCTAssertEqual(OneEventESPN.asked, "https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard/\(id)")
    }

    func testItSurvivesBeingSaved() throws {
        let known = snapshot(fetched: at(27, 9), live: liveGame(3, 0), last: atBears, next: atVikings)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "FavoriteWidgetTests"))
        defer { defaults.removePersistentDomain(forName: "FavoriteWidgetTests") }
        FavoriteSnapshotStore.save([packers.widgetKey: known, warriors.widgetKey: known], favorites: [packers], to: defaults)
        XCTAssertEqual(FavoriteSnapshotStore.read(from: defaults), [packers.widgetKey: known])
    }
}

private final class OneEventESPN: URLProtocol {
    static var body = Data()
    static var asked = ""

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        Self.asked = url.absoluteString
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class FavoriteSnapshotLoaderTests: XCTestCase {

    private struct NoAnswer: Error {}

    private func load(_ teams: [FavoriteTeam], known: inout [String: FavoriteSnapshot], now: Date, fails: Bool = false,
                      clock: () -> Date = { Date() }) async -> (snapshots: [FavoriteSnapshot], asked: [String]) {
        var asked: [String] = []
        let loader = FavoriteSnapshotLoader(
            schedule: { team in
                asked.append(team.widgetKey)
                if fails { throw NoAnswer() }
                return []
            },
            scoreboardGame: { _, _ in throw NoAnswer() })
        let snapshots = await loader.load(teams, known: &known, now: now, clock: clock)
        return (snapshots, asked)
    }

    func testItAsksOnlyAboutWhatMayHaveChanged() {
        let quiet = snapshot(fetched: at(27, 9), last: atBears, next: atVikings)
        XCTAssertFalse(FavoriteSnapshotLoader.needsUpdate(quiet, now: at(27, 11)))
        XCTAssertTrue(FavoriteSnapshotLoader.needsUpdate(quiet, now: at(27, 13)))
        let live = snapshot(fetched: at(27, 14), live: liveGame(3, 0))
        XCTAssertFalse(FavoriteSnapshotLoader.needsUpdate(live, now: at(27, 14).addingTimeInterval(5)))
        XCTAssertTrue(FavoriteSnapshotLoader.needsUpdate(live, now: at(27, 14, 15)))
        let starting = snapshot(fetched: at(28, 11), next: atVikings)
        XCTAssertFalse(FavoriteSnapshotLoader.needsUpdate(starting, now: at(28, 11, 59)))
        XCTAssertTrue(FavoriteSnapshotLoader.needsUpdate(starting, now: at(28, 12, 3)))
    }

    func testTwoTeamsWithOneIdStayApart() async {
        var known: [String: FavoriteSnapshot] = [:]
        let first = await load([packers, warriors], known: &known, now: at(27, 9))
        XCTAssertEqual(first.asked, ["NFL-9", "NBA-9"])
        XCTAssertEqual(first.snapshots.map(\.team), [packers, warriors])
        let again = await load([warriors, packers], known: &known, now: at(27, 9, 30))
        XCTAssertEqual(again.asked, [])
        XCTAssertEqual(again.snapshots.map(\.team), [warriors, packers])
    }

    func testAFailureKeepsWhatWasKnownAndAsksAgain() async {
        let old = snapshot(fetched: at(27, 9), last: atBears)
        var known = [packers.widgetKey: old]
        let failed = await load([packers, warriors], known: &known, now: at(27, 14), fails: true)
        XCTAssertEqual(failed.snapshots[0].last, atBears)
        XCTAssertTrue(failed.snapshots.allSatisfy(\.updateFailed))
        // What's kept is still the old answer, so the next time asks for both.
        XCTAssertEqual(known, [packers.widgetKey: old])
        let retried = await load([packers, warriors], known: &known, now: at(27, 14, 15))
        XCTAssertEqual(retried.asked.count, 2)
        XCTAssertFalse(retried.snapshots.contains(where: \.updateFailed))
    }

    func testItStopsAskingWhenTimeIsShort() async {
        var known: [String: FavoriteSnapshot] = [:]
        var clock = at(27, 9)
        let made = await load([packers, warriors, badgers], known: &known, now: at(27, 9)) {
            clock += 12
            return clock
        }
        XCTAssertEqual(made.asked, ["NFL-9"])
        XCTAssertEqual(made.snapshots.count, 3)
    }

    func testWhenItAsksNext() {
        let now = at(27, 9)
        func next(_ snapshots: FavoriteSnapshot...) -> Date { FavoriteTimeline.nextUpdate(for: snapshots, now: now) }
        XCTAssertEqual(next(snapshot(fetched: now, last: atBears, next: atVikings)), at(27, 12))
        XCTAssertEqual(next(snapshot(fetched: now, next: atVikings), snapshot(warriors, fetched: now, live: liveGame(1, 0))), at(27, 9, 15))
        let soon = GameInfo(date: at(27, 10), opponent: "Miami Heat", abbreviation: "MIA", isAway: false)
        XCTAssertEqual(next(snapshot(fetched: now, next: soon)), at(27, 10, 3))
        XCTAssertEqual(next(FavoriteSnapshot(failedFor: packers, now: now)), at(27, 9, 15))
    }

    func testItsDrawnAgainWhenTheWordsChange() {
        let known = snapshot(fetched: at(27, 9), next: atVikings)
        XCTAssertEqual(FavoriteTimeline.moments(for: [known], now: at(27, 9)),
                       [at(27, 9), at(27, 21), at(28, 0), at(28, 12), at(28, 16), at(29, 0)])
        let live = snapshot(fetched: at(27, 14, 40), live: liveGame(3, 0))
        XCTAssertEqual(FavoriteTimeline.moments(for: [live], now: at(27, 14, 40))[1], at(27, 15, 25))
    }
}

final class WidgetLinkTests: XCTestCase {
    func testALinkOpensItsOwnTeam() throws {
        XCTAssertEqual(WidgetLink.favorite(for: WidgetLink.url(for: warriors), in: [packers, warriors]), warriors)
        XCTAssertEqual(WidgetLink.favorite(for: WidgetLink.url(for: packers), in: [warriors, packers]), packers)
        XCTAssertNil(WidgetLink.favorite(for: WidgetLink.url(for: badgers), in: [packers]))
        XCTAssertNil(WidgetLink.favorite(for: try XCTUnwrap(URL(string: "https://example.com/favorite?team=NFL-9")), in: [packers]))
    }
}

/// Needs a signed build, which the workflow's simulator build isn't.
final class FavoritesShareTests: XCTestCase {
    func testWhatTheAppSharesTheWidgetReads() throws {
        let before = FavoritesShare.read()
        try XCTSkipIf(before == .unavailable, "this build isn't signed for the keychain")
        defer { if case .teams(let teams) = before { FavoritesShare.save(teams) } }
        FavoritesShare.save([])
        XCTAssertTrue(FavoritesShare.save([packers, warriors]))
        XCTAssertEqual(FavoritesShare.read(), .teams([packers, warriors]))
        XCTAssertFalse(FavoritesShare.save([packers, warriors]), "nothing changed")
        XCTAssertTrue(FavoritesShare.save([]))
        XCTAssertEqual(FavoritesShare.read(), .teams([]))
    }
}

// MARK: - Nothing cut off

/// Draws each size as iOS does and reads it back with text recognition, since nobody is there
/// to look at it. What was asked for and isn't in the picture was cut off or squeezed out.
@MainActor
final class FavoriteWidgetPictureTests: XCTestCase {

    private struct Shape {
        let name: String
        let size: CGSize
        /// What iOS leaves around the content.
        let margin: CGFloat
    }

    /// The smallest and largest iPhones' widgets.
    private let small = [Shape(name: "small, small phone", size: CGSize(width: 148, height: 148), margin: 16),
                         Shape(name: "small, large phone", size: CGSize(width: 170, height: 170), margin: 16)]
    private let medium = [Shape(name: "medium, small phone", size: CGSize(width: 321, height: 148), margin: 16),
                          Shape(name: "medium, large phone", size: CGSize(width: 364, height: 170), margin: 16)]
    private let large = [Shape(name: "large, small phone", size: CGSize(width: 321, height: 324), margin: 16),
                         Shape(name: "large, large phone", size: CGSize(width: 364, height: 382), margin: 16)]
    private let lock = [Shape(name: "Lock Screen", size: CGSize(width: 160, height: 72), margin: 0)]
    private let textSizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility2, .accessibility5]

    private func plain(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber }.map { character -> Character in
            switch character {
            case "l", "i": return "1"
            case "o":      return "0"
            default:       return character
            }
        })
    }

    private struct Seen {
        let text: String
        /// In points from the top left.
        let box: CGRect
    }

    private func read(_ image: CGImage, size: CGSize) throws -> [Seen] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { found in
            guard let text = found.topCandidates(1).first?.string else { return nil }
            let box = found.boundingBox
            return Seen(text: text, box: CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
                                                width: box.width * size.width, height: box.height * size.height))
        }.sorted { $0.box.minY < $1.box.minY }
    }

    /// The darkest and lightest the picture gets, 0 to 1: text and what's behind it.
    private func contrast(_ image: CGImage) throws -> Double {
        let width = 200, height = 200
        var pixels = [UInt8](repeating: 0, count: width * height)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return Double(pixels.max()! - pixels.min()!) / 255
    }

    private func picture(_ view: some View, _ shape: Shape, text: DynamicTypeSize, scheme: ColorScheme,
                         scale: CGFloat = 3, _ label: String) throws -> CGImage {
        let drawn = view
            .padding(shape.margin)
            .frame(width: shape.size.width, height: shape.size.height)
            .background(scheme == .dark ? Color.black : Color.white)
            .environment(\.dynamicTypeSize, text)
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: drawn)
        renderer.scale = scale
        let image = try XCTUnwrap(renderer.cgImage, label)
        XCTAssertEqual(image.width, Int(shape.size.width * scale), label)
        XCTAssertGreaterThan(try contrast(image), 0.7, "\(label): the text is hard to see")
        return image
    }

    /// What's read from a picture, checked to be inside the widget.
    private func seen(_ view: some View, _ shape: Shape, text: DynamicTypeSize, scale: CGFloat = 3,
                      _ label: String) throws -> [Seen] {
        let seen = try read(picture(view, shape, text: text, scheme: .light, scale: scale, label), size: shape.size)
        print("WIDGET \(label): " + seen.map { "[\($0.text)] \(Int($0.box.minX)),\(Int($0.box.minY)) \(Int($0.box.width))x\(Int($0.box.height))" }.joined(separator: " | "))
        for item in seen {
            XCTAssertFalse(item.text.contains("…") || item.text.hasSuffix("..."), "\(label): cut off at \(item.text)")
            // The boxes are loose, by up to 10 points at the end of a line of large text. Lines wrap,
            // so what matters is the bottom, where one too many would run over.
            XCTAssertTrue(CGRect(origin: .zero, size: shape.size).insetBy(dx: -4, dy: shape.margin - 5).contains(item.box),
                          "\(label): \(item.text) runs past the edge, at \(item.box)")
        }
        return seen
    }

    /// Whether some whole set of lines is there. Which set depends on what fits.
    /// Reading a picture is slow, and dark mode lays out the same, so dark is only checked for contrast.
    private func check(_ view: some View, _ shape: Shape, _ label: String, oneOf choices: [[String]]) throws {
        _ = try picture(view, shape, text: .large, scheme: .dark, "\(label), \(shape.name), dark")
        for size in textSizes {
            let label = "\(label), \(shape.name), text \(size)"
            // Recognition can misread a letter that's there, so a second look at a picture of
            // another size. What's cut off stays so.
            var missing: [[String]] = []
            for scale in [3, 2] as [CGFloat] where !missing.contains(where: \.isEmpty) {
                let text = plain(try seen(view, shape, text: size, scale: scale, label).map(\.text).joined())
                missing = choices.map { lines in lines.filter { !text.contains(plain($0)) } }
            }
            XCTAssertTrue(missing.contains { $0.isEmpty }, "\(label): missing \(missing.min { $0.count < $1.count } ?? [])")
        }
    }

    private let now = at(27, 14, 40)

    private var cases: [(String, FavoriteSnapshot)] {
        let timberwolves = FavoriteTeam(id: "16", sport: .nba, displayName: "Minnesota Timberwolves", abbreviation: "MIN",
                                        color: nil, logoURLString: nil)
        let next = GameInfo(date: at(30, 19, 30), opponent: "Golden State Warriors", abbreviation: "GS", isAway: true)
        var old = snapshot(badgers, fetched: at(27, 9), last: atBears, next: next)
        old.updateFailed = true
        return [("live", snapshot(fetched: now, live: liveGame(17, 14))),
                ("last and next", snapshot(timberwolves, fetched: now, last: atBears, next: next)),
                ("not updated", old),
                ("nothing", snapshot(fetched: now))]
    }

    /// What the small size may show: everything, or the main line under the name or its letters.
    private func choices(_ snapshot: FavoriteSnapshot) -> [[String]] {
        let words = FavoriteWords(snapshot: snapshot, now: now)
        return [[words.name] + words.lines, [words.name, words.line], [words.shortName, words.line]]
    }

    func testSmall() throws {
        for shape in small {
            for (name, snapshot) in cases {
                try check(FavoriteTeamView(content: .teams([snapshot], more: 0), now: now), shape, name, oneOf: choices(snapshot))
            }
        }
    }

    func testLockScreen() throws {
        for (name, snapshot) in cases {
            let words = FavoriteWords(snapshot: snapshot, now: now)
            // iOS doesn't let the Lock Screen's text grow as far.
            let view = FavoriteTeamLockView(content: .teams([snapshot], more: 0), now: now).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            try check(view, lock[0], name, oneOf: [[snapshot.team.displayName] + words.lines])
        }
    }

    func testMediumAndLarge() throws {
        let teams = cases.map(\.1)
        for shape in medium + large {
            // At least the first team that's playing, whole, however large the text.
            let words = FavoriteWords(snapshot: teams[0], now: now)
            try check(FavoriteTeamsView(content: .teams(teams, more: 0), now: now), shape, "four teams",
                      oneOf: [[words.name, words.line], [words.shortName, words.line]])
            try check(FavoriteTeamsView(content: .teams([teams[1]], more: 0), now: now), shape, "one team",
                      oneOf: choices(teams[1]))
        }
    }

    /// At ordinary text, this many teams, so a change that quietly shows fewer is noticed.
    func testHowManyTeamsFit() throws {
        let teams = cases.map(\.1)
        func shown(_ shape: Shape) throws -> [String] {
            let text = plain(try seen(FavoriteTeamsView(content: .teams(teams, more: 0), now: now), shape,
                                      text: .large, "count, \(shape.name)").map(\.text).joined())
            return teams.map { FavoriteWords(snapshot: $0, now: now).name }.filter { text.contains(plain($0)) }
        }
        XCTAssertGreaterThanOrEqual(try shown(medium[0]).count, 2)
        XCTAssertGreaterThanOrEqual(try shown(medium[1]).count, 2)
        XCTAssertEqual(try shown(large[0]).count, 4)
        XCTAssertEqual(try shown(large[1]).count, 4)
    }

    func testMessages() throws {
        for content in [FavoritesContent.noFavorites, .openApp, .locked, .loading] {
            let message = try XCTUnwrap(content.message)
            for shape in small.prefix(1) {
                try check(FavoriteTeamView(content: content, now: now), shape, message.title, oneOf: [[message.title, message.detail]])
            }
            for shape in medium.prefix(1) {
                try check(FavoriteTeamsView(content: content, now: now), shape, message.title, oneOf: [[message.title, message.detail]])
            }
        }
    }
}
