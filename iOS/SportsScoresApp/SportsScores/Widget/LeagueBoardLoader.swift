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

    private func fetch(_ league: Sport, now: Date) async throws -> [Game] {
        if league.usesWeekNavigation { return try await games(league, nil) }
        let today = ScoreboardDay.today(now: now)
        let todays = try await games(league, today).filter { ScoreboardDay.belongsOnToday($0, now: now) }
        guard todays.isEmpty else { return todays }
        async let next = nearest(league, from: today, days: Array(1...Self.daysAhead))
        async let last = nearest(league, from: today, days: (1...Self.daysBack).map { -$0 })
        var seen: Set<String> = []
        return try await (last + next).filter { seen.insert($0.id).inserted }
    }

    private func nearest(_ league: Sport, from today: Date, days: [Int]) async throws -> [Game] {
        let started = Date()
        for day in days where Date().timeIntervalSince(started) < Self.timeLimit {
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
    static let mostMoments = 8

    /// When to ask again. iOS may take longer.
    static func nextUpdate(for board: LeagueBoard?, now: Date) -> Date {
        let soon = now.addingTimeInterval(15 * 60)
        guard let board, !board.updateFailed, !board.games.contains(where: { $0.widgetPhase == .live }) else { return soon }
        let starts = board.games
            .filter { $0.widgetPhase == .upcoming && $0.timeValid != false && $0.date > now.addingTimeInterval(-FavoriteSnapshot.lateStart) }
            // Just after the start, or every quarter hour while it's late.
            .map { max($0.date.addingTimeInterval(3 * 60), soon) }
        return (starts + [now.addingTimeInterval(FavoriteSnapshotLoader.goodFor)]).min()!
    }

    /// The moments the words change on their own: a live score getting old, a game's start,
    /// and midnight.
    static func moments(for board: LeagueBoard?, now: Date) -> [Date] {
        guard let board else { return [now] }
        var dates = Set(board.games.filter { $0.widgetPhase == .upcoming && $0.timeValid != false }.map(\.date))
        if board.live > 0 { dates.insert(board.fetched.addingTimeInterval(FavoriteWords.liveFor)) }
        let day = Calendar.current.startOfDay(for: now)
        for days in 1...2 { Calendar.current.date(byAdding: .day, value: days, to: day).map { _ = dates.insert($0) } }
        let end = now.addingTimeInterval(2 * 24 * 3600)
        return [now] + dates.filter { $0 > now && $0 <= end }.sorted().prefix(mostMoments - 1)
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
