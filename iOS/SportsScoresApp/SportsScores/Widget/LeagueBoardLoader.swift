//
//  LeagueBoardLoader.swift
//  SportsScores
//
//  Gets the League Scores widget its games. Football goes by the week, as on its Scores
//  screen, and every other league by the day: today's games, or with none today, the nearest
//  days that have some.
//

import Foundation

struct LeagueBoardLoader {
    /// A league's games on a day, or with no day, in the current week.
    var games: (Sport, Date?) async throws -> [Game]

    /// With no games today: how far it looks, ahead for the next ones and back for the last.
    static let daysAhead = 7
    static let daysBack = 3
    /// iOS ends a widget that takes too long, so it stops looking after this.
    static let timeLimit: TimeInterval = 15

    static func live(_ settings: WidgetSettings) -> LeagueBoardLoader {
        let session = FavoriteSnapshotLoader.makeSession()
        let espn = ESPNAPIService(session: session)
        let cfl = CFLAPIService(session: session)
        return LeagueBoardLoader { league, day in
            if league.usesCFLSource { return try await cfl.fetchRound(index: nil).games }
            if let day { return try await espn.fetchGames(for: league, date: day) }
            return try await espn.fetchFootballGames(for: league, ncaafCoverage: settings.collegeFootball).games
        }
    }

    /// What there is now, or `known` marked as old when nobody answers. Nil when that isn't
    /// there either.
    func load(_ league: Sport, known: LeagueBoard?, now: Date = Date()) async -> LeagueBoard? {
        do {
            return LeagueBoard(league: league, games: try await fetch(league, now: now), now: now)
        } catch {
            var old = known
            old?.updateFailed = true
            return old
        }
    }

    /// Time ran out before it had looked everywhere, which isn't the same as no games.
    private struct OutOfTime: Error {}

    private func fetch(_ league: Sport, now: Date) async throws -> [Game] {
        let started = Date()
        if league.usesWeekNavigation { return try await games(league, nil) }
        let today = ScoreboardDay.today(now: now)
        let todays = try await games(league, today).filter { ScoreboardDay.belongsOnToday($0, now: now) }
        guard todays.isEmpty else { return todays }
        async let next = nearest(league, from: today, days: Array(1...Self.daysAhead), started: started)
        async let last = nearest(league, from: today, days: (1...Self.daysBack).map { -$0 }, started: started)
        let (back, ahead) = (try? await last, try? await next)
        let found = (back ?? []) + (ahead ?? [])
        // What one way found is worth showing. Nothing is only true when both looked.
        if found.isEmpty && (back == nil || ahead == nil) { throw OutOfTime() }
        var seen: Set<String> = []
        return found.filter { seen.insert($0.id).inserted }
    }

    private func nearest(_ league: Sport, from today: Date, days: [Int], started: Date) async throws -> [Game] {
        for day in days {
            guard Date().timeIntervalSince(started) < Self.timeLimit else { throw OutOfTime() }
            guard let date = Calendar.current.date(byAdding: .day, value: day, to: today) else { continue }
            let found = try await games(league, date)
            if !found.isEmpty { return found }
        }
        return []
    }
}

// MARK: - When

enum LeagueTimeline {
    /// Each drawing costs memory, and iOS usually asks again before more than a few are used.
    static let mostStarts = 5

    /// When to ask again. iOS may take longer.
    static func nextUpdate(for board: LeagueBoard?, now: Date) -> Date {
        let soon = now.addingTimeInterval(15 * 60)
        guard let board, !board.updateFailed, !board.isUnderWay else { return soon }
        // Just after the start, or every quarter hour while it's late.
        let start = board.firstStart.map { max($0.addingTimeInterval(3 * 60), soon) }
        return min(start ?? .distantFuture, now.addingTimeInterval(FavoriteSnapshotLoader.goodFor))
    }

    /// The moments the words change on their own: a game's start, the scores getting old, and
    /// midnight. Two days of them, in case iOS doesn't let the widget update.
    static func moments(for board: LeagueBoard?, now: Date) -> [Date] {
        guard let board else { return [now] }
        let starts = Set(board.games.filter { $0.widgetPhase == .upcoming && $0.timeValid != false && $0.date > now }.map(\.date))
        let day = Calendar.current.startOfDay(for: now)
        let midnights = [1, 2].compactMap { Calendar.current.date(byAdding: .day, value: $0, to: day) }
        let dates = Set(starts.sorted().prefix(mostStarts) + midnights + [board.fetched.addingTimeInterval(FavoriteWords.liveFor)])
        let end = now.addingTimeInterval(2 * 24 * 3600)
        return [now] + dates.filter { $0 > now && $0 <= end }.sorted()
    }
}

// MARK: - What was found before

/// Kept by the widget itself, so it still has something to show with no connection.
enum LeagueBoardStore {
    private static func key(_ league: Sport) -> String { "leagueBoard1-\(league.rawValue)" }

    static func read(_ league: Sport, from defaults: UserDefaults = .standard) -> LeagueBoard? {
        defaults.data(forKey: key(league)).flatMap { try? JSONDecoder().decode(LeagueBoard.self, from: $0) }
    }

    static func save(_ board: LeagueBoard, to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(board), forKey: key(board.league))
    }
}
