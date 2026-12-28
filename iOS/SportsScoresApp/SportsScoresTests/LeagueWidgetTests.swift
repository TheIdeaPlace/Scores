//
//  LeagueWidgetTests.swift
//  SportsScoresTests
//
//  The League Scores widget: which games come first, what VoiceOver says, which days it asks
//  ESPN about, and, drawn at each size and read back, whether any of its text is cut off.
//

import SwiftUI
import XCTest
@testable import SportsScores

/// Sunday is December 27, in the phone's own time zone, since that's what the words go by.
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

/// iOS writes a time with a narrow space before AM and PM.
private func plainSpaces(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

private let playing = Game.GameStatus(state: "in", detail: "5:12 - 3rd Quarter", period: 3, clock: "5:12", name: "STATUS_IN_PROGRESS")
private let final = Game.GameStatus(state: "post", detail: "Final", period: 4, clock: "0:00", name: "STATUS_FINAL")
private let scheduled = Game.GameStatus(state: "pre", detail: "Scheduled", period: 0, clock: "0:00", name: "STATUS_SCHEDULED")

private func status(_ state: String, _ detail: String, _ name: String? = nil) -> Game.GameStatus {
    Game.GameStatus(state: state, detail: detail, period: nil, clock: nil, name: name)
}

private func game(_ id: String, _ date: Date, _ status: Game.GameStatus, score: (Int, Int)? = nil, rank: Int? = nil,
                  timeValid: Bool? = nil) -> Game {
    Game(id: id, name: "", shortName: "", date: date, status: status,
         homeTeam: Game.Team(id: "9", name: "Packers", abbreviation: "GB", displayName: "Green Bay Packers", score: score?.1, record: nil, logo: nil),
         awayTeam: Game.Team(id: "3", name: "Bears", abbreviation: "CHI", displayName: "Chicago Bears", score: score?.0, record: nil, logo: nil, rank: rank),
         venue: nil, broadcasts: [], situation: nil, seasonType: 2, timeValid: timeValid)
}

final class LeagueBoardTests: XCTestCase {

    private func order(_ games: [Game], _ now: Date) -> [String] { LeagueBoard.ordered(games, now: now).map(\.id) }

    func testLiveGamesComeFirstThenResultsThenTodaysOthers() {
        let games = [
            game("thursday", at(24, 19), final, score: (1, 2)),
            game("tonight", at(27, 19), scheduled),
            game("noon", at(27, 12), final, score: (1, 2)),
            game("called off", at(27, 12), status("post", "Postponed", "STATUS_POSTPONED")),
            game("later live", at(27, 15), playing, score: (1, 2)),
            game("morning", at(27, 9), final, score: (1, 2)),
            game("monday", at(28, 19), scheduled),
            game("live", at(27, 14), playing, score: (1, 2)),
            game("this afternoon", at(27, 17), scheduled),
        ]
        XCTAssertEqual(order(games, at(27, 16)), ["live", "later live", "noon", "morning", "this afternoon", "tonight",
                                                  "called off", "monday", "thursday"])
        XCTAssertEqual(order(games.reversed(), at(27, 16)), order(games, at(27, 16)))
    }

    func testADelayedOrSuspendedGameComesAfterTheOnesBeingPlayed() {
        let games = [game("suspended", at(27, 11), status("post", "Suspended", "STATUS_SUSPENDED"), score: (3, 2)),
                     game("delayed", at(27, 12), status("in", "Rain Delay")), game("live", at(27, 13), playing, score: (1, 2)),
                     game("over", at(27, 10), final, score: (1, 2))]
        XCTAssertEqual(order(games, at(27, 14)), ["live", "suspended", "delayed", "over"])
    }

    func testARankedTeamComesBeforeTheRestOfItsKind() {
        let games = [game("a", at(27, 12), playing, score: (1, 2)), game("b", at(27, 13), playing, score: (1, 2), rank: 12),
                     game("c", at(27, 14), playing, score: (1, 2), rank: 3), game("d", at(27, 11), final, score: (1, 2), rank: 1)]
        XCTAssertEqual(order(games, at(27, 16)), ["c", "b", "a", "d"])
    }

    func testItCountsEveryGameAndKeepsTheFirst() {
        let games = (0..<144).map { game("\($0)", at(27, 12), $0 < 30 ? playing : final, score: (1, 2)) }
        let board = LeagueBoard(league: .ncaam, games: games, now: at(27, 14))
        XCTAssertEqual([board.total, board.live, board.games.count], [144, 30, LeagueBoard.mostGames])
        XCTAssertTrue(board.games.allSatisfy(\.isBeingPlayed))
    }

    func testItSurvivesBeingSaved() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "LeagueWidgetTests"))
        defer { defaults.removePersistentDomain(forName: "LeagueWidgetTests") }
        let board = LeagueBoard(league: .nfl, games: [game("1", at(27, 12), playing, score: (14, 17))], now: at(27, 14))
        LeagueBoardStore.save(board, to: defaults)
        let read = try XCTUnwrap(LeagueBoardStore.read(.nfl, from: defaults))
        XCTAssertEqual(read.fetched, board.fetched)
        XCTAssertEqual(read.games.map(\.homeTeam.score), [17])
        XCTAssertNil(LeagueBoardStore.read(.nba, from: defaults))
    }
}

final class LeagueWordsTests: XCTestCase {

    private let fetched = at(27, 14, 40)

    private func words(_ games: [Game], league: Sport = .nfl, now: Date? = nil) -> LeagueWords {
        LeagueWords(board: LeagueBoard(league: league, games: games, now: fetched), now: now ?? fetched)
    }

    /// What's seen and what's heard for one game.
    private func check(_ game: Game, now: Date? = nil, seen: String, heard: String, line: UInt = #line) {
        let words = self.words([game], now: now)
        XCTAssertEqual(plainSpaces(words.status(game)), seen, line: line)
        let spoken = plainSpaces(words.spoken(game, names: .full))
        XCTAssertEqual(String(spoken.drop { $0 != "." }.dropFirst(2)), heard, line: line)
    }

    func testALiveGame() {
        let live = game("1", at(27, 12), playing, score: (14, 17))
        XCTAssertEqual(words([live]).matchup(live), "CHI 14 @ GB 17")
        XCTAssertEqual(words([live]).spoken(live, names: .full), "Chicago Bears 14 at Green Bay Packers 17. Live, 5:12, 3rd Quarter.")
        XCTAssertEqual(words([live]).spoken(live, names: .mascot), "Bears 14 at Packers 17. Live, 5:12, 3rd Quarter.")
        check(live, seen: "Live 5:12 - 3rd", heard: "Live, 5:12, 3rd Quarter.")
        // iOS may not let the widget update for hours, and it mustn't go on saying "live".
        check(live, now: at(27, 15, 30), seen: "5:12 - 3rd", heard: "Was live at 2:40 PM, 5:12, 3rd Quarter.")
        check(live, now: at(28, 9), seen: "5:12 - 3rd", heard: "Was live at 2:40 PM yesterday, 5:12, 3rd Quarter.")
    }

    func testOtherSportsWordsForALiveGame() {
        func live(_ detail: String) -> Game { game("1", at(27, 12), status("in", detail, "STATUS_IN_PROGRESS"), score: (1, 0)) }
        check(live("Halftime"), seen: "Live Halftime", heard: "Live, Halftime.")
        let half = Game.GameStatus(state: "in", detail: "HT", period: 1, clock: "45'+2'", name: "STATUS_HALFTIME")
        check(game("1", at(27, 12), half, score: (1, 0)), seen: "Live Halftime", heard: "Live, Halftime.")
        check(live("67'"), seen: "Live min 67", heard: "Live, Minute 67.")
        check(live("45'+2'"), seen: "Live min 45+2", heard: "Live, Minute 45 plus 2.")
        check(live("End of 1st Period"), seen: "Live End of 1st", heard: "Live, End of 1st Period.")
        check(live("Top 5th"), seen: "Live Top 5th", heard: "Live, Top 5th.")
        check(live("8:41 - 2nd Half"), seen: "Live 8:41 - 2nd", heard: "Live, 8:41, 2nd Half.")
    }

    func testDelayedAndSuspendedGamesArentLive() {
        let delayed = game("1", at(27, 12), status("in", "Rain Delay", "STATUS_RAIN_DELAY"))
        check(delayed, seen: "Rain Delay", heard: "Rain Delay.")
        check(game("1", at(27, 12), status("in", "Delayed", "STATUS_DELAYED"), score: (1, 0)), seen: "Delayed", heard: "Delayed.")
        let suspended = game("2", at(27, 12), status("post", "Suspended", "STATUS_SUSPENDED"), score: (3, 2))
        check(suspended, seen: "Suspended", heard: "Suspended.")
        XCTAssertEqual(LeagueBoard(league: .mlb, games: [delayed, suspended], now: fetched).live, 0)
    }

    func testResults() {
        check(game("1", at(27, 12), final, score: (14, 17)), seen: "Final", heard: "Final.")
        check(game("1", at(24, 19), status("post", "Final/OT", "STATUS_FINAL"), score: (14, 17)),
              seen: "Final/OT Thu", heard: "Final in overtime, Thursday.")
        check(game("1", at(26, 19), status("post", "FT", "STATUS_FULL_TIME"), score: (1, 1)), seen: "Final Sat", heard: "Final, yesterday.")
        check(game("1", at(12, 19), final, score: (14, 17)), seen: "Final Dec 12", heard: "Final, Saturday, December 12.")
        for (detail, seen, heard) in [("Final/10", "Final/10", "Final in 10 innings."), ("Final/SO", "Final/SO", "Final in a shootout."),
                                      ("Final/3OT", "Final/3OT", "Final in 3 overtimes."), ("AET", "Final/ET", "Final after extra time."),
                                      ("Forfeit", "Forfeit", "Forfeit."), ("Abandoned", "Abandoned", "Abandoned."),
                                      ("FT-Pens", "Final/pens", "Final on penalties.")] {
            check(game("1", at(27, 9), status("post", detail), score: (2, 0)), seen: seen, heard: heard)
        }
        let chelsea = Game.Team(id: "1", name: "Chelsea", abbreviation: "CHE", displayName: "Chelsea", score: 1, record: nil, logo: nil, isWinner: true)
        let arsenal = Game.Team(id: "2", name: "Arsenal", abbreviation: "ARS", displayName: "Arsenal", score: 1, record: nil, logo: nil, isWinner: false)
        let cup = Game(id: "1", name: "", shortName: "", date: at(27, 9), status: status("post", "FT-Pens"), homeTeam: chelsea, awayTeam: arsenal,
                       venue: nil, broadcasts: [], situation: nil, seasonType: 2)
        XCTAssertEqual(words([cup]).spoken(cup, names: .full), "Arsenal 1 at Chelsea 1. Final, Chelsea won on penalties.")
    }

    func testGamesToCome() {
        check(game("1", at(27, 15, 25), scheduled), seen: "3:25 PM", heard: "Today at 3:25 PM.")
        check(game("1", at(28, 19, 15), scheduled), seen: "Mon 7:15 PM", heard: "Tomorrow at 7:15 PM.")
        check(game("1", at(31, 12), scheduled, timeValid: false), seen: "Thu TBD", heard: "Thursday, time not set.")
        check(game("1", at(27, 15, 25), scheduled), now: at(27, 15, 26), seen: "Was due 3:25 PM", heard: "Was due to start today at 3:25 PM, with no update since.")
        check(game("1", at(27, 14, 30), scheduled), seen: "Due 2:30 PM", heard: "Due to start today at 2:30 PM.")
        check(game("1", at(27, 15), status("post", "Postponed", "STATUS_POSTPONED")), seen: "Postponed", heard: "Postponed.")
    }

    func testTheHeadingSaysWhatsLiveAndHowMuchIsShown() {
        let live = game("1", at(27, 12), playing, score: (14, 17))
        let games = [live, live, live, game("2", at(27, 19), scheduled)]
        XCTAssertEqual(plainSpaces(words(games).spokenHeading(showing: 2)), "NFL scores, as of 2:40 PM. 3 live. Showing 2 of 4 games.")
        XCTAssertEqual(plainSpaces(words(games).caption(showing: 2)), "2 of 4, as of 2:40 PM")
        XCTAssertEqual(plainSpaces(words(games).caption(showing: 4)), "As of 2:40 PM")
        XCTAssertEqual(plainSpaces(words(games).shortCaption(showing: 2)), "2 of 4, 2:40 PM")
        XCTAssertEqual(plainSpaces(words(games, now: at(28, 9)).shortCaption(showing: 4)), "As of Sun 2:40 PM")
        XCTAssertEqual(plainSpaces(words(games, now: at(27, 16)).spokenHeading(showing: 4)), "NFL scores, as of 2:40 PM. 3 were live then. 4 games.")
        XCTAssertEqual(plainSpaces(words([games[3]], league: .ncaam).spokenHeading(showing: 1)),
                       "NCAA Men's Basketball scores, as of 2:40 PM. None live. 1 game.")
        XCTAssertEqual(plainSpaces(words([games[3]], now: at(27, 16)).spokenHeading(showing: 1)), "NFL scores, as of 2:40 PM. None were live then. 1 game.")
        var old = LeagueBoard(league: .nfl, games: [live], now: fetched)
        old.updateFailed = true
        XCTAssertEqual(plainSpaces(LeagueWords(board: old, now: at(28, 9)).spokenHeading(showing: 1)),
                       "NFL scores, as of 2:40 PM yesterday. The latest update failed. 1 was live then. 1 game.")
    }

    /// ESPN's real answers: every game has both teams and says where it stands.
    func testRealScoreboardsReadWell() throws {
        for url in try Fixtures.named("scoreboard_") {
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
            guard parts.count > 1, let league = Sport(rawValue: String(parts[1])), Sport.widgetLeagues.contains(league),
                  let response = try? JSONDecoder().decode(ScoreboardResponse.self, from: Data(contentsOf: url)) else { continue }
            let games = try response.events.map { try Game(from: $0) }
            let words = LeagueWords(board: LeagueBoard(league: league, games: games, now: fetched), now: fetched)
            for game in words.board.games {
                let spoken = words.spoken(game, names: .full)
                XCTAssertFalse(spoken.hasPrefix(" ") || spoken.contains("  ") || spoken.contains(". .") || spoken.contains("'."), "\(url.lastPathComponent): \(spoken)")
                XCTAssertFalse(words.status(game).isEmpty, spoken)
            }
            if let first = words.board.games.first { print("LEAGUE \(url.lastPathComponent): \(words.matchup(first)) | \(words.status(first)) | \(words.spoken(first, names: .full))") }
        }
    }
}

final class LeagueBoardLoaderTests: XCTestCase {

    private struct NoAnswer: Error {}

    private func load(_ league: Sport, _ games: [Int: [Game]], fails: Bool = false, known: LeagueBoard? = nil,
                      now: Date = at(27, 14)) async -> (board: LeagueBoard?, asked: [Int?]) {
        let asked = Asked()
        let loader = LeagueBoardLoader { _, date in
            let day = date.map { Calendar.current.component(.day, from: $0) }
            await asked.add(day)
            if fails { throw NoAnswer() }
            return games[day ?? 0] ?? []
        }
        let board = await loader.load(league, known: known, now: now)
        return (board, await asked.days)
    }

    private actor Asked {
        var days: [Int?] = []
        func add(_ day: Int?) { days.append(day) }
    }

    func testFootballGoesByTheWeek() async {
        let made = await load(.nfl, [0: [game("1", at(24, 19), final, score: (1, 2))]])
        XCTAssertEqual(made.asked, [nil])
        XCTAssertEqual(made.board?.total, 1)
    }

    func testOthersGoByTheDay() async {
        let made = await load(.nba, [27: [game("1", at(27, 19), scheduled)], 28: [game("2", at(28, 19), scheduled)]])
        XCTAssertEqual(made.asked, [27])
        XCTAssertEqual(made.board?.games.map(\.id), ["1"])
        // Until 5 AM it's still last night's scoreboard.
        let late = await load(.nba, [27: [game("1", at(27, 23), playing, score: (1, 2))]], now: at(28, 1))
        XCTAssertEqual(late.board?.live, 1)
    }

    func testWithNoneTodayItFindsTheNearestDays() async {
        let made = await load(.soccerEPL, [25: [game("last", at(25, 9), final, score: (1, 2))],
                                           30: [game("next", at(30, 9), scheduled)], 31: [game("after", at(31, 9), scheduled)]])
        XCTAssertEqual(made.board?.games.map(\.id), ["last", "next"])
        XCTAssertEqual(Set(made.asked), [27, 26, 25, 28, 29, 30])
        let none = await load(.mlb, [:])
        XCTAssertEqual(none.board?.total, 0)
    }

    func testNoAnswerForAnotherDayIsntNoGames() async {
        func load(_ days: [Int: [Game]]) async -> LeagueBoard? {
            await LeagueBoardLoader { _, date in
                guard let found = days[Calendar.current.component(.day, from: date!)] else { throw NoAnswer() }
                return found
            }.load(.nba, known: nil, now: at(27, 14))
        }
        let nothing = await load([27: []])
        XCTAssertNil(nothing)
        let onlyLast = await load([27: [], 26: [game("last", at(26, 19), final, score: (1, 2))]])
        XCTAssertEqual(onlyLast?.games.map(\.id), ["last"])
    }

    func testAFailureKeepsWhatWasKnown() async {
        let known = LeagueBoard(league: .nba, games: [game("1", at(27, 12), playing, score: (1, 2))], now: at(27, 13))
        let failed = await load(.nba, [:], fails: true, known: known)
        XCTAssertEqual(failed.board?.fetched, at(27, 13))
        XCTAssertEqual(failed.board?.updateFailed, true)
        let nothing = await load(.nba, [:], fails: true)
        XCTAssertNil(nothing.board)
    }

    func testWhenItAsksNextAndIsDrawnAgain() {
        let now = at(27, 9)
        func board(_ games: Game...) -> LeagueBoard { LeagueBoard(league: .nfl, games: games, now: now) }
        func next(_ board: LeagueBoard?) -> Date { LeagueTimeline.nextUpdate(for: board, now: now) }
        XCTAssertEqual(next(nil), at(27, 9, 15))
        XCTAssertEqual(next(board(game("1", at(27, 8), playing, score: (1, 2)))), at(27, 9, 15))
        XCTAssertEqual(next(board(game("1", at(27, 8), status("in", "Rain Delay")))), at(27, 9, 15))
        XCTAssertEqual(next(board(game("1", at(27, 11), scheduled), game("2", at(27, 19), scheduled))), at(27, 11, 3))
        XCTAssertEqual(next(board(game("1", at(26, 19), final, score: (1, 2)))), at(27, 12))
        let live = board(game("1", at(27, 8), playing, score: (1, 2)), game("2", at(27, 12), scheduled), game("3", at(27, 12), scheduled))
        XCTAssertEqual(LeagueTimeline.moments(for: live, now: now), [now, at(27, 9, 45), at(27, 12), at(28, 0), at(29, 0)])
        // Ranked teams come first, and an unranked game can still be the next to start.
        let ranked = (0..<20).map { game("\($0)", at(27, 13), scheduled, rank: 1) } + [game("early", at(27, 10), scheduled)]
        XCTAssertEqual(next(LeagueBoard(league: .ncaam, games: ranked, now: now)), at(27, 10, 3))
        let many = LeagueBoard(league: .ncaam, games: (0..<20).map { game("\($0)", at(27, 10, $0), scheduled) }, now: now)
        XCTAssertEqual(Array(LeagueTimeline.moments(for: many, now: now).suffix(3)), [at(27, 10, 4), at(28, 0), at(29, 0)])
    }
}

final class LeagueLinkTests: XCTestCase {
    func testALinkOpensItsOwnGameOrLeague() throws {
        for link in [WidgetLink.league(.nfl), .league(.soccerCONCACAF), .game(id: "401772510", .ncaam)] {
            XCTAssertEqual(WidgetLink(link.url), link)
        }
        for bad in ["sportsscores://game?league=NFL", "sportsscores://game?league=NFL&id=1/../2", "sportsscores://league?league=PGA",
                    "sportsscores://league?league=Nope", "https://example.com/league?league=NFL"] {
            XCTAssertNil(WidgetLink(try XCTUnwrap(URL(string: bad))), bad)
        }
    }

    /// Needs a signed build, which the workflow's simulator build isn't.
    func testTheAppsSettingsReachTheWidget() throws {
        try XCTSkipIf(FavoritesShare.read() == .unavailable, "this build isn't signed for the keychain")
        let before = WidgetSettings.read()
        defer { before.save() }
        WidgetSettings().save()
        let chosen = WidgetSettings(teamNames: .mascot, collegeFootball: .fbs)
        XCTAssertTrue(chosen.save())
        XCTAssertEqual(WidgetSettings.read(), chosen)
        XCTAssertFalse(chosen.save(), "nothing changed")
    }
}

// MARK: - Nothing cut off

@MainActor
final class LeagueWidgetPictureTests: WidgetPictureTestCase {

    private let now = at(27, 14, 40)

    /// A Sunday of sixteen games, with everything a status can be.
    private var sunday: LeagueBoard {
        let teams = ["ARI", "ATL", "BAL", "BUF", "CAR", "CHI", "CIN", "CLE", "DAL", "DEN", "DET", "GB", "HOU", "IND", "JAX", "KC",
                     "LV", "LAC", "LAR", "MIA", "MIN", "NE", "NO", "NYG", "NYJ", "PHI", "PIT", "SF", "SEA", "TB", "TEN", "WSH"]
        let statuses: [(Game.GameStatus, Date, (Int, Int)?)] = [
            (playing, at(27, 12), (14, 17)), (status("in", "End of 3rd Quarter"), at(27, 12), (24, 21)), (status("in", "Halftime"), at(27, 12), (3, 10)),
            (playing, at(27, 12), (20, 27)), (playing, at(27, 12), (31, 28)), (final, at(27, 9), (13, 16)), (status("post", "Final/OT"), at(27, 9), (23, 26)),
            (scheduled, at(27, 15, 25), nil), (scheduled, at(27, 15, 25), nil), (scheduled, at(27, 19, 20), nil), (final, at(26, 12), (34, 37)),
            (final, at(26, 16), (17, 20)), (scheduled, at(28, 19, 15), nil), (final, at(25, 12), (10, 13)), (final, at(24, 19), (28, 30)), (final, at(25, 16), (22, 25)),
        ]
        let games = statuses.enumerated().map { index, item in
            func team(_ name: String, _ score: Int?) -> Game.Team {
                Game.Team(id: name, name: name, abbreviation: name, displayName: name, score: score, record: nil, logo: nil)
            }
            return Game(id: String(format: "%02d", index), name: "", shortName: "", date: item.1, status: item.0,
                        homeTeam: team(teams[index * 2 + 1], item.2?.1), awayTeam: team(teams[index * 2], item.2?.0),
                        venue: nil, broadcasts: [], situation: nil, seasonType: 2)
        }
        return LeagueBoard(league: .nfl, games: games, now: now)
    }

    private func view(_ board: LeagueBoard, _ size: LeagueScoresView.Size) -> LeagueScoresView {
        LeagueScoresView(league: board.league, content: .board(board), names: .full, now: now, size: size)
    }

    /// Counts the games in the picture and wants that many whole, in order, each with its teams,
    /// score and status, under a heading that gives the same count. So a game that's cut off,
    /// left out or miscounted fails.
    private func check(_ board: LeagueBoard, _ size: LeagueScoresView.Size, _ shape: Shape, _ name: String) throws {
        let words = LeagueWords(board: board, now: now)
        _ = try picture(view(board, size), shape, text: .large, scheme: .dark, "\(name), \(shape.name), dark")
        for textSize in textSizes {
            let label = "\(name), \(shape.name), text \(textSize)"
            var problems: [[String]] = []
            // Recognition can misread a letter that's there, so a second look at another size.
            for scale in [3, 2] as [CGFloat] where !problems.contains(where: \.isEmpty) {
                let text = plain(try seen(view(board, size), shape, text: textSize, scale: scale, label).map(\.text).joined())
                func has(_ line: String) -> Bool { text.contains(plain(line)) }
                let count = board.games.filter { has(words.matchup($0)) }.count
                var missing = board.games.prefix(count).flatMap { [words.matchup($0), words.status($0)] }.filter { !has($0) }
                if count == 0 { missing.append("any game") }
                if !has(board.league.widgetTitle) && !has(board.league.shortWidgetTitle) { missing.append("the league") }
                // With room for only one game, there may be none for when it's from.
                if ![words.caption(showing: count), words.shortCaption(showing: count)].contains(where: has) && !(count == 1 && size != .large) {
                    missing.append(words.caption(showing: count))
                }
                problems.append(missing)
                print("LEAGUE \(label): \(count) games")
            }
            XCTAssertTrue(problems.contains { $0.isEmpty }, "\(label): missing \(problems)")
        }
    }

    func testSmall() throws { for shape in small { try check(sunday, .small, shape, "Sunday") } }
    func testMedium() throws { for shape in medium { try check(sunday, .medium, shape, "Sunday") } }
    func testLarge() throws { for shape in large { try check(sunday, .large, shape, "Sunday") } }

    func testALongLeagueNameAndOneGame() throws {
        let long = Game(id: "1", name: "", shortName: "", date: at(31, 19, 30), status: scheduled,
                        homeTeam: Game.Team(id: "1", name: "", abbreviation: "UNCG", displayName: "UNC Greensboro", score: nil, record: nil, logo: nil),
                        awayTeam: Game.Team(id: "2", name: "", abbreviation: "SEMO", displayName: "Southeast Missouri", score: nil, record: nil, logo: nil),
                        venue: nil, broadcasts: [], situation: nil, seasonType: 2)
        for league in [Sport.ncaawb, .soccerCONCACAF, .soccerUCL] {
            let board = LeagueBoard(league: league, games: [long], now: now)
            for (shape, size) in [(small[0], LeagueScoresView.Size.small), (medium[0], .medium), (large[0], .large)] {
                try check(board, size, shape, league.rawValue)
            }
        }
    }

    /// At ordinary text, this many games, so a change that quietly shows fewer is noticed.
    func testHowManyGamesFit() throws {
        func shown(_ shape: Shape, _ size: LeagueScoresView.Size) throws -> Int {
            let words = LeagueWords(board: sunday, now: now)
            let text = plain(try seen(view(sunday, size), shape, text: .large, "count, \(shape.name)").map(\.text).joined())
            return sunday.games.filter { text.contains(plain(words.matchup($0))) }.count
        }
        let counts = try [shown(small[0], .small), shown(small[1], .small), shown(medium[0], .medium), shown(medium[1], .medium),
                          shown(large[0], .large), shown(large[1], .large)]
        print("LEAGUE FITS \(counts)")
        for (count, least) in zip(counts, [2, 2, 4, 5, 13, 15]) { XCTAssertGreaterThanOrEqual(count, least, "\(counts)") }
    }

    func testMessages() throws {
        for (content, text) in [(LeagueContent.failed, "Can't get scores right now."), (.loading, "Loading scores."),
                                (.board(LeagueBoard(league: .mlb, games: [], now: now)), "No games in the next week.")] {
            for (shape, size) in [(small[0], LeagueScoresView.Size.small), (medium[0], .medium)] {
                try check(LeagueScoresView(league: .mlb, content: content, names: .full, now: now, size: size), shape, text, oneOf: [["MLB", text]])
            }
        }
    }
}
