//
//  LeagueBoard.swift
//  SportsScores
//
//  What the League Scores widget knows about one league, which of its games come first, and
//  the words for them: short ones to look at, whole sentences for VoiceOver.
//

import Foundation

extension Sport {
    /// The leagues the League Scores widget offers: the ones with games and scores. Golf and
    /// auto racing have leaderboards instead.
    static var widgetLeagues: [Sport] { liveScoresLeagues + [.cfl] }

    /// The league's name over its scores: "NFL", "Premier League", "NCAA Men's Basketball".
    var widgetTitle: String { isCollegeSport || isSoccer ? displayName : rawValue }

    /// Where there's little room.
    var shortWidgetTitle: String {
        if self == .soccerCONCACAF { return "CONCACAF" }
        return isCollegeSport ? rawValue : widgetTitle
    }
}

struct LeagueBoard: Codable {
    let league: Sport
    let fetched: Date
    /// The ones to show first, and no more than any widget has room for.
    let games: [Game]
    /// How many there are in all.
    let total: Int
    let live: Int
    /// One is being played, delayed or suspended, so the scores may change at any time.
    let isUnderWay: Bool
    /// When the first one still to come starts. It may not be among `games`.
    let firstStart: Date?
    /// The latest try to update it failed, so this is what was known before.
    var updateFailed = false

    /// More than the largest iPhone widget holds.
    static let mostGames = 20

    init(league: Sport, games: [Game], now: Date) {
        self.league = league
        fetched = now
        self.games = Array(Self.ordered(games, now: now).prefix(Self.mostGames))
        total = games.count
        live = games.filter(\.isBeingPlayed).count
        isUnderWay = games.contains { $0.widgetPhase == .live }
        // One hours past its start that hasn't begun isn't about to.
        firstStart = games.filter {
            $0.widgetPhase == .upcoming && $0.timeValid != false && now.timeIntervalSince($0.date) < FavoriteSnapshot.lateStart
        }.map(\.date).min()
    }

    /// Live games, then today's results, latest first, then today's games to come, soonest
    /// first, then other days', nearest first. College games with a ranked team come before
    /// the rest of their kind, since a Saturday has over a hundred.
    static func ordered(_ games: [Game], now: Date) -> [Game] {
        let calendar = Calendar.current
        let today = ScoreboardDay.today(now: now)
        func key(_ game: Game) -> [Double] {
            let start = game.date.timeIntervalSince1970
            let rank = Double([game.awayTeam.rank, game.homeTeam.rank].compactMap { $0 }.min() ?? 99)
            // One that's delayed or suspended comes after the ones being played.
            if game.widgetPhase == .live { return [0, game.isBeingPlayed ? 0 : 1, rank, start] }
            guard ScoreboardDay.startsOnToday(game.date, now: now) else {
                let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: game.date)).day ?? 0
                return [4, Double(abs(days)), rank, start]
            }
            switch game.widgetPhase {
            case .final:     return [1, 0, rank, -start]
            case .off:       return [3, 0, rank, start]
            default:         return [2, 0, rank, start]
            }
        }
        // Two games level on all of it go by id, so an update doesn't shuffle them.
        return games.map { (game: $0, key: key($0)) }
            .sorted { $0.key == $1.key ? $0.game.id < $1.game.id : $0.key.lexicographicallyPrecedes($1.key) }
            .map(\.game)
    }
}

extension Game {
    enum WidgetPhase { case live, final, upcoming, off }

    /// A suspended game is halted, not over, so it's with the live ones, as in Live Scores.
    var widgetPhase: WidgetPhase {
        if status.isPostponed || status.isCancelled { return .off }
        if status.isLive || status.isSuspended { return .live }
        return status.isCompleted ? .final : .upcoming
    }

    /// A delayed game is "in progress" to ESPN, even before it begins, when it has no score.
    var isBeingPlayed: Bool {
        status.isLive && !status.isSuspended && status.name?.contains("DELAY") != true
            && (awayTeam.score != nil || homeTeam.score != nil)
    }
}

// MARK: - Examples

extension LeagueBoard {
    /// Made-up scores for the widget gallery, before there are real ones.
    static func example(now: Date) -> LeagueBoard {
        func game(_ id: String, _ away: (String, String, Int?), _ home: (String, String, Int?), _ status: Game.GameStatus,
                  hours: Double) -> Game {
            func team(_ team: (String, String, Int?)) -> Game.Team {
                Game.Team(id: team.1, name: team.0, abbreviation: team.1, displayName: team.0, score: team.2, record: nil, logo: nil)
            }
            return Game(id: id, name: "", shortName: "", date: now.addingTimeInterval(hours * 3600), status: status,
                        homeTeam: team(home), awayTeam: team(away), venue: nil, broadcasts: [], situation: nil, seasonType: 2)
        }
        func live(_ detail: String) -> Game.GameStatus {
            Game.GameStatus(state: "in", detail: detail, period: nil, clock: nil, name: "STATUS_IN_PROGRESS")
        }
        let final = Game.GameStatus(state: "post", detail: "Final", period: nil, clock: nil, name: "STATUS_FINAL")
        return LeagueBoard(league: .nfl, games: [
            game("1", ("Chicago Bears", "CHI", 14), ("Green Bay Packers", "GB", 17), live("5:12 - 3rd Quarter"), hours: -2),
            game("2", ("Dallas Cowboys", "DAL", 20), ("Philadelphia Eagles", "PHI", 24), live("2:03 - 4th Quarter"), hours: -1.99),
            game("3", ("Miami Dolphins", "MIA", 10), ("Buffalo Bills", "BUF", 10), live("Halftime"), hours: -1.98),
            game("4", ("Denver Broncos", "DEN", 27), ("Las Vegas Raiders", "LV", 13), final, hours: -0.01),
            game("5", ("Seattle Seahawks", "SEA", 23), ("Los Angeles Rams", "LAR", 21), final, hours: -0.02),
        ], now: now)
    }
}

// MARK: - Words

/// The words for a league's scores at one moment.
struct LeagueWords {
    let board: LeagueBoard
    let now: Date

    private var clock: WidgetClock { WidgetClock(now: now) }
    /// iOS decides when a widget may update. Past this, a live score is only what it was.
    fileprivate var isCurrent: Bool { now.timeIntervalSince(board.fetched) < FavoriteWords.liveFor }

    /// Beside the league's name: "5 of 16, as of 2:40 PM".
    func caption(showing count: Int) -> String {
        count < board.total ? "\(count) of \(board.total), as of \(clock.moment(board.fetched))" : "As of \(clock.moment(board.fetched))"
    }

    /// The same where there's less room: "5 of 16, 2:40 PM".
    func shortCaption(showing count: Int) -> String {
        let when = [clock.isToday(board.fetched) ? nil : clock.shortDay(board.fetched), clock.time(board.fetched)].compactMap { $0 }.joined(separator: " ")
        return count < board.total ? "\(count) of \(board.total), \(when)" : "As of \(when)"
    }

    /// The heading as VoiceOver reads it, which says up front whether anything is live.
    func spokenHeading(showing count: Int) -> String {
        var sentences = ["\(board.league.widgetTitle) scores, as of \(clock.spokenMoment(board.fetched))"]
        if board.updateFailed { sentences.append("The latest update failed") }
        if board.live > 0 {
            sentences.append(isCurrent ? "\(board.live) live" : "\(board.live) \(board.live == 1 ? "was" : "were") live then")
        } else if board.total > 0 {
            sentences.append(isCurrent ? "None live" : "None were live then")
        }
        if count < board.total {
            sentences.append("Showing \(count) of \(board.total) games")
        } else if board.total > 0 {
            sentences.append("\(board.total) \(board.total == 1 ? "game" : "games")")
        }
        return sentences.joined(separator: ". ") + "."
    }

    // MARK: One game, to look at

    /// "CHI 14 @ GB 17"
    func matchup(_ game: Game) -> String {
        func side(_ team: Game.Team) -> String { team.abbreviation + (team.score.map { " \($0)" } ?? "") }
        return "\(side(game.awayTeam)) \(game.matchupSymbol) \(side(game.homeTeam))"
    }

    /// "Live 5:12 - 3rd", "Final", "3:25 PM", "Sat 7:15 PM"
    func status(_ game: Game) -> String {
        let day = clock.isToday(game.date) ? nil : clock.shortDay(game.date)
        switch game.widgetPhase {
        case .live:
            let detail = Self.shortened(game.status.isSuspended ? "Suspended" : Self.progress(game))
            return isCurrent && game.isBeingPlayed ? "Live \(detail)" : detail
        case .final:
            return [Self.result(game), day].compactMap { $0 }.joined(separator: " ")
        case .off:
            return [game.status.isPostponed ? "Postponed" : "Canceled", day].compactMap { $0 }.joined(separator: " ")
        case .upcoming:
            guard game.timeValid != false else { return "\(day ?? "Today") TBD" }
            let time = [day, clock.time(game.date)].compactMap { $0 }.joined(separator: " ")
            return game.date > now ? time : isCurrent ? "Due \(time)" : "Was due \(time)"
        }
    }

    // MARK: One game, to hear

    /// The whole game as VoiceOver reads it, in one go.
    func spoken(_ game: Game, names: TeamNamePreference) -> String {
        func side(_ team: Game.Team) -> String { team.voiceOverName(for: names) + (team.score.map { " \($0)" } ?? "") }
        return "\(side(game.awayTeam)) \(game.matchupWord) \(side(game.homeTeam)). \(spokenStatus(game, names: names))."
    }

    private func spokenStatus(_ game: Game, names: TeamNamePreference) -> String {
        let day = clock.isToday(game.date) ? nil : clock.spokenDay(game.date)
        func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
        switch game.widgetPhase {
        case .live:
            // A dash is silent, or read as one, depending on the punctuation setting.
            let detail = game.status.isSuspended ? "Suspended" : Self.progress(game).replacingOccurrences(of: " - ", with: ", ")
            guard game.isBeingPlayed else { return detail }
            return isCurrent ? "Live, \(detail)" : "Was live at \(clock.spokenMoment(board.fetched)), \(detail)"
        case .final:
            return [Self.spokenResult(game, names: names), day].compactMap { $0 }.joined(separator: ", ")
        case .off:
            return [game.status.isPostponed ? "Postponed" : "Canceled", day].compactMap { $0 }.joined(separator: ", ")
        case .upcoming:
            guard game.timeValid != false else { return "\(capitalized(clock.spokenDay(game.date))), time not set" }
            let when = "\(clock.spokenDay(game.date)) at \(clock.time(game.date))"
            if game.date > now { return capitalized(when) }
            return isCurrent ? "Due to start \(when)" : "Was due to start \(when), with no update since"
        }
    }

    // MARK: Pieces

    /// Where a game is: "5:12 - 3rd Quarter", and in soccer "Minute 67" for ESPN's "67'".
    private static func progress(_ game: Game) -> String {
        // ESPN's soccer clock stays at the minute the half ended.
        if game.status.detail == "HT" { return "Halftime" }
        let text = game.status.displayText
        guard text.hasSuffix("'"), text.first?.isNumber == true else { return text }
        return "Minute " + text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "+", with: " plus ")
    }

    /// How it ended: "Final", "Final/OT", or ESPN's word when it wasn't played out, such as "Forfeit".
    private static func result(_ game: Game) -> String {
        let detail = game.status.detail
        switch detail {
        case "FT", "":   return "Final"
        case "AET":      return "Final/ET"
        case "FT-Pens":  return "Final/pens"
        default:         return detail
        }
    }

    private static func spokenResult(_ game: Game, names: TeamNamePreference) -> String {
        let result = Self.result(game)
        guard result.hasPrefix("Final/") else { return result }
        let how = String(result.dropFirst(6))
        switch how {
        case "OT":   return "Final in overtime"
        case "SO":   return "Final in a shootout"
        case "ET":   return "Final after extra time"
        case "pens":
            // The score is level, so it doesn't say who went through.
            let winner = [game.awayTeam, game.homeTeam].first { $0.isWinner == true }
            return winner.map { "Final, \($0.voiceOverName(for: names)) won on penalties" } ?? "Final on penalties"
        default:
            if Int(how) != nil { return "Final in \(how) innings" }
            if how.hasSuffix("OT"), let times = Int(how.dropLast(2)) { return "Final in \(times) overtimes" }
            return "Final, \(how)"
        }
    }

    private static func shortened(_ detail: String) -> String {
        detail.replacingOccurrences(of: #" (Quarter|Period|Half|Inning)\b"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "Minute ", with: "min ").replacingOccurrences(of: " plus ", with: "+")
    }
}
