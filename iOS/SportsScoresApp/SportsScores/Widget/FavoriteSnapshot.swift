//
//  FavoriteSnapshot.swift
//  SportsScores
//
//  What the widget knows about one favorite team, and the words for it: short ones to look
//  at, whole sentences for VoiceOver. Which game is live, last and next is FavoriteCardGames'
//  rule, the one behind the team's card in Team Hub.
//

import Foundation

struct FavoriteSnapshot: Codable, Equatable {

    struct GameInfo: Codable, Equatable {
        let date: Date
        let timeIsKnown: Bool
        let opponentName: String
        let opponentAbbreviation: String
        /// "@" for an away game. A neutral site is "vs", like a home game.
        let isAway: Bool
        var teamScore: Int?
        var opponentScore: Int?
        /// ESPN's words for a game being played: "5:12 - 3rd Quarter".
        var status: String?
        var label: String?

        init(_ game: ScheduleGame, teamId: String) {
            let opponent = FavoriteCardGames.opponent(in: game, forTeamId: teamId)
            let isHome = game.homeTeam.id == teamId
            date = game.date
            timeIsKnown = game.timeIsKnown
            opponentName = opponent.displayName
            opponentAbbreviation = opponent.abbreviation
            isAway = FavoriteCardGames.location(of: game, forTeamId: teamId) == "@"
            teamScore = isHome ? game.homeTeam.score : game.awayTeam.score
            opponentScore = opponent.score
            status = game.isInProgress ? game.statusText : nil
            label = game.label
        }
    }

    let team: FavoriteTeam
    let fetched: Date
    var live: GameInfo?
    var last: GameInfo?
    var next: GameInfo?
    /// The latest try to update it failed, so this is what was known before.
    var updateFailed = false

    /// How long past its start a game ESPN hasn't started yet is still the one to show.
    static let lateStart: TimeInterval = 4 * 3600

    /// - Parameter scoreboard: the live game as the scoreboard has it. A schedule gives no
    ///   score for a game being played.
    init(team: FavoriteTeam, schedule: [ScheduleGame], scoreboard: Game?, now: Date) {
        self.team = team
        fetched = now
        let games = FavoriteCardGames(schedule: schedule, now: now)
        last = games.last.map { GameInfo($0, teamId: team.id) }
        // A game past its start that ESPN still has as to come is about to begin, or late.
        let due = schedule.first {
            !$0.isCompleted && !$0.isInProgress && !$0.isCalledOff && $0.timeIsKnown
                && $0.date <= now && now.timeIntervalSince($0.date) < Self.lateStart
        }
        next = (due ?? games.next).map { GameInfo($0, teamId: team.id) }

        guard let playing = games.live else { return }
        var game = GameInfo(playing, teamId: team.id)
        guard let scoreboard, scoreboard.id == playing.id else {
            live = game
            return
        }
        let isHome = scoreboard.homeTeam.id == team.id
        game.teamScore = isHome ? scoreboard.homeTeam.score : scoreboard.awayTeam.score
        game.opponentScore = isHome ? scoreboard.awayTeam.score : scoreboard.homeTeam.score
        if scoreboard.status.isPostponed || scoreboard.status.isCancelled { return }
        // A suspended game is over for the day but not a result: the score stands, and will go on.
        if scoreboard.status.isCompleted && !scoreboard.status.isSuspended {
            // Over, before the schedule caught up.
            game.status = nil
            last = game
        } else {
            game.status = scoreboard.status.displayText
            live = game
        }
    }

    /// A team nothing is known about, because the first try failed.
    init(failedFor team: FavoriteTeam, now: Date) {
        self.team = team
        fetched = now
        updateFailed = true
    }
}

// MARK: - An example

extension FavoriteSnapshot.GameInfo {
    /// A made-up game, for the widget gallery and the tests.
    init(date: Date, opponent: String, abbreviation: String, isAway: Bool,
         score: (Int, Int)? = nil, status: String? = nil, label: String? = nil, timeIsKnown: Bool = true) {
        self.date = date
        self.timeIsKnown = timeIsKnown
        opponentName = opponent
        opponentAbbreviation = abbreviation
        self.isAway = isAway
        teamScore = score?.0
        opponentScore = score?.1
        self.status = status
        self.label = label
    }
}

extension FavoriteSnapshot {
    /// What the widget gallery shows before there are favorites.
    static func examples(now: Date) -> [FavoriteSnapshot] {
        func team(_ id: String, _ sport: Sport, _ name: String, _ abbreviation: String) -> FavoriteSnapshot {
            FavoriteSnapshot(failedFor: FavoriteTeam(id: id, sport: sport, displayName: name, abbreviation: abbreviation,
                                                     color: nil, logoURLString: nil), now: now)
        }
        func evening(daysAway: Int) -> Date {
            let calendar = Calendar.current
            let day = calendar.date(byAdding: .day, value: daysAway, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day) ?? day
        }
        var packers = team("9", .nfl, "Green Bay Packers", "GB")
        packers.last = GameInfo(date: evening(daysAway: -1), opponent: "Chicago Bears", abbreviation: "CHI", isAway: false, score: (27, 20))
        packers.next = GameInfo(date: evening(daysAway: 6), opponent: "Minnesota Vikings", abbreviation: "MIN", isAway: true)
        var bucks = team("15", .nba, "Milwaukee Bucks", "MIL")
        bucks.last = GameInfo(date: evening(daysAway: -2), opponent: "Boston Celtics", abbreviation: "BOS", isAway: true, score: (108, 112))
        bucks.next = GameInfo(date: evening(daysAway: 1), opponent: "Miami Heat", abbreviation: "MIA", isAway: false)
        var brewers = team("8", .mlb, "Milwaukee Brewers", "MIL")
        brewers.last = GameInfo(date: evening(daysAway: -1), opponent: "St. Louis Cardinals", abbreviation: "STL", isAway: false, score: (5, 3))
        brewers.next = GameInfo(date: evening(daysAway: 2), opponent: "Chicago Cubs", abbreviation: "CHC", isAway: true)
        return [packers, bucks, brewers].map { snapshot in
            var shown = snapshot
            shown.updateFailed = false
            return shown
        }
    }
}

// MARK: - Words

/// The words for a team at one moment. The widget is drawn ahead of time for later moments,
/// so "today" and "live" go by `now` and not by when the scores came.
struct FavoriteWords {
    let snapshot: FavoriteSnapshot
    let now: Date

    /// iOS decides when a widget may update. Past this, a live score is only what it was.
    static let liveFor: TimeInterval = 45 * 60
    /// Past this, whatever is shown says when it's from.
    static let currentFor: TimeInterval = 12 * 3600
    /// How long after its start the last game comes before the next one.
    private static let resultFor: TimeInterval = 18 * 3600

    private var team: FavoriteTeam { snapshot.team }
    private var liveIsCurrent: Bool { now.timeIntervalSince(snapshot.fetched) < Self.liveFor }

    /// The next game, once its start has passed without word that it began.
    private var due: FavoriteSnapshot.GameInfo? {
        next.flatMap { $0.timeIsKnown && $0.date <= now ? $0 : nil }
    }

    /// Long past its start, with no update since, a game has surely been played.
    private var next: FavoriteSnapshot.GameInfo? {
        snapshot.next.flatMap { now.timeIntervalSince($0.date) < FavoriteSnapshot.lateStart || !$0.timeIsKnown ? $0 : nil }
    }

    /// Being played, or about to be: shown first when there isn't room for every team.
    var isPressing: Bool { snapshot.live != nil || due != nil }

    var hasLiveScore: Bool { snapshot.live != nil }

    // MARK: To look at

    /// A college has a team in several sports, so it says which.
    var name: String {
        team.sport.isCollegeSport ? "\(team.displayName), \(team.sport.rawValue)" : team.displayName
    }

    var shortName: String {
        team.sport.isCollegeSport ? "\(team.abbreviation) \(team.sport.rawValue)" : team.abbreviation
    }

    /// Everything there is to show, one thing to a line.
    var lines: [String] {
        if let live = snapshot.live {
            return [liveLine(live), live.status].compactMap { $0 }
        }
        if let due { return [dueLine(due)] }
        let both = [snapshot.last.map(lastLine), next.map(nextLine)].compactMap { $0 }
        return both.isEmpty ? [nothing] : both
    }

    /// The one thing that matters most.
    var line: String {
        if snapshot.live != nil { return lines.joined(separator: ", ") }
        if let due { return dueLine(due) }
        if let last = snapshot.last, next == nil || now.timeIntervalSince(last.date) < Self.resultFor {
            return lastLine(last)
        }
        return next.map(nextLine) ?? nothing
    }

    /// When a live score is from.
    var asOf: String { "As of \(time(snapshot.fetched))" }

    /// Set only when what's shown may be old: updating failed, or iOS hasn't let it for a while.
    var notUpdated: String? {
        isOld ? "Not updated since \(moment(snapshot.fetched))" : nil
    }

    private var isOld: Bool {
        let knowsSomething = snapshot.live != nil || snapshot.last != nil || snapshot.next != nil
        return knowsSomething
            && (snapshot.updateFailed || now.timeIntervalSince(snapshot.fetched) >= Self.currentFor)
    }

    private var nothing: String { snapshot.updateFailed ? "Can't get games right now" : "No games scheduled" }

    private func place(_ game: FavoriteSnapshot.GameInfo) -> String {
        "\(game.isAway ? "@" : "vs") \(game.opponentAbbreviation)"
    }

    private func liveLine(_ game: FavoriteSnapshot.GameInfo) -> String {
        let score = score(game).map { " \($0.0)-\($0.1)" } ?? ""
        return "\(liveIsCurrent ? "Live" : moment(snapshot.fetched)): \(place(game))\(score)"
    }

    private func dueLine(_ game: FavoriteSnapshot.GameInfo) -> String {
        "Due to start: \(place(game)), \(time(game.date))"
    }

    private func lastLine(_ game: FavoriteSnapshot.GameInfo) -> String {
        guard let (mine, theirs) = score(game) else { return "Last: \(place(game)), \(day(game.date))" }
        let result = mine > theirs ? "W" : mine < theirs ? "L" : "T"
        return "Last: \(result) \(place(game)) \(mine)-\(theirs), \(day(game.date))"
    }

    private func nextLine(_ game: FavoriteSnapshot.GameInfo) -> String {
        "Next: \(place(game)), \(day(game.date))\(game.timeIsKnown ? " \(time(game.date))" : "")"
    }

    // MARK: To hear

    /// The whole team as VoiceOver reads it, in one go.
    var spoken: String {
        let who = team.sport.isCollegeSport ? "\(team.displayName), \(team.sport.displayName)" : team.displayName
        var sentences = [who]
        if let live = snapshot.live {
            sentences.append(spokenLive(live))
        } else if let due {
            sentences.append("Due to start at \(time(due.date)), \(spokenPlace(due))\(spokenLabel(due))")
        } else {
            if let last = snapshot.last { sentences.append(spokenLast(last)) }
            if let next { sentences.append(spokenNext(next)) }
            if sentences.count == 1 { sentences.append(nothing) }
        }
        // An old live score has said its time already.
        if isOld && snapshot.live == nil { sentences.append("Not updated since \(spokenMoment(snapshot.fetched))") }
        return sentences.joined(separator: ". ") + "."
    }

    private func spokenPlace(_ game: FavoriteSnapshot.GameInfo) -> String {
        "\(game.isAway ? "at" : "against") \(game.opponentName)"
    }

    private func spokenLabel(_ game: FavoriteSnapshot.GameInfo) -> String {
        game.label.map { ", \($0)" } ?? ""
    }

    private func spokenLive(_ game: FavoriteSnapshot.GameInfo) -> String {
        var words: String
        if let (mine, theirs) = score(game) {
            let how = mine > theirs ? "leading" : mine < theirs ? "trailing" : "tied with"
            words = "\(how) \(game.opponentName) \(mine) to \(theirs)"
        } else {
            words = "playing \(game.opponentName)"
        }
        // A dash is silent, or read as one, depending on the punctuation setting.
        if let status = game.status { words += ", " + status.replacingOccurrences(of: " - ", with: ", ") }
        return liveIsCurrent ? "Live now, \(words), as of \(time(snapshot.fetched))"
                             : "At \(spokenMoment(snapshot.fetched)) they were \(words)"
    }

    private func spokenLast(_ game: FavoriteSnapshot.GameInfo) -> String {
        guard let (mine, theirs) = score(game) else {
            return "Last game \(spokenPlace(game)), \(spokenDay(game.date))\(spokenLabel(game))"
        }
        let result = mine > theirs ? "won" : mine < theirs ? "lost" : "tied"
        return "Last game, \(result) \(mine) to \(theirs) \(spokenPlace(game)), \(spokenDay(game.date))\(spokenLabel(game))"
    }

    private func spokenNext(_ game: FavoriteSnapshot.GameInfo) -> String {
        let when = game.timeIsKnown ? " at \(time(game.date))" : ", time not set"
        return "Next game \(spokenPlace(game)), \(spokenDay(game.date))\(when)\(spokenLabel(game))"
    }

    // MARK: Pieces

    private func score(_ game: FavoriteSnapshot.GameInfo) -> (Int, Int)? {
        guard let mine = game.teamScore, let theirs = game.opponentScore else { return nil }
        return (mine, theirs)
    }

    private func time(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }

    /// A time today, or a day and a time.
    private func moment(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? time(date) : "\(day(date)) \(time(date))"
    }

    private func spokenMoment(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? time(date) : "\(time(date)) \(spokenDay(date))"
    }

    private func day(_ date: Date) -> String { dayText(date, near: "EEE", far: "MMM d", capitalized: true) }

    private func spokenDay(_ date: Date) -> String { dayText(date, near: "EEEE", far: "EEEE, MMMM d", capitalized: false) }

    private func dayText(_ date: Date, near: String, far: String, capitalized: Bool) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0:  return capitalized ? "Today" : "today"
        case 1:  return capitalized ? "Tomorrow" : "tomorrow"
        case -1: return capitalized ? "Yesterday" : "yesterday"
        default:
            let format = DateFormatter()
            // A weekday alone means the nearest one, so seven days off gets its date.
            format.dateFormat = abs(days) < 7 ? near : far
            return format.string(from: date)
        }
    }
}
