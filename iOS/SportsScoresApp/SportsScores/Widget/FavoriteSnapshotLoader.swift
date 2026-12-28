//
//  FavoriteSnapshotLoader.swift
//  SportsScores
//
//  Gets the widget its teams: which need asking about again, what to keep when ESPN doesn't
//  answer, and when to draw and ask next. iOS gives a widget a few dozen updates a day, little
//  memory and little time, so it asks for one team at a time and only when something may have
//  changed.
//

import Foundation

struct FavoriteSnapshotLoader {
    var schedule: (FavoriteTeam) async throws -> [ScheduleGame]
    /// The scoreboard's copy of one game, for its score while it's played.
    var scoreboardGame: (String, Sport) async throws -> Game
    /// Told of each new answer as it comes, so it's kept even if iOS stops the widget partway.
    var didLoad: (FavoriteSnapshot) -> Void = { _ in }

    /// The most teams a widget asks about. The largest size shows fewer.
    static let mostTeams = 10
    /// How long a team with nothing going on is good for.
    static let goodFor: TimeInterval = 3 * 3600
    /// Two widgets updating together ask once.
    static let justAsked: TimeInterval = 60
    /// Stops asking for more teams after this long, since iOS ends a widget that takes too long.
    static let timeLimit: TimeInterval = 20

    /// Nothing kept in memory, and no waiting out a slow answer as the app does.
    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    static let live: FavoriteSnapshotLoader = {
        let session = makeSession()
        let espn = ESPNAPIService(session: session)
        let cfl = CFLAPIService(session: session)
        return FavoriteSnapshotLoader(
            schedule: { team in
                team.sport.usesCFLSource
                    ? try await cfl.fetchSchedule(teamId: team.id)
                    : try await espn.fetchFavoriteCardSchedule(teamId: team.id, sport: team.sport)
            },
            scoreboardGame: { id, sport in try await espn.fetchScoreboardGame(id: id, sport: sport) }
        )
    }()

    static func needsUpdate(_ snapshot: FavoriteSnapshot, now: Date) -> Bool {
        let age = now.timeIntervalSince(snapshot.fetched)
        if age < 0 || age > goodFor { return true }
        let mayHaveChanged = snapshot.live != nil || snapshot.next.map { $0.timeIsKnown && $0.date <= now } ?? false
        return mayHaveChanged && age > justAsked
    }

    /// The teams in the order given. `known` is what was found before, by `widgetKey`, and
    /// comes back with what's new in it.
    func load(_ teams: [FavoriteTeam], known: inout [String: FavoriteSnapshot],
              now: Date = Date(), clock: () -> Date = Date.init) async -> [FavoriteSnapshot] {
        let started = clock()
        var snapshots: [FavoriteSnapshot] = []
        for team in teams {
            // A team renamed or recolored in the app is the same team.
            let before = known[team.widgetKey]
            if let before, before.team == team, !Self.needsUpdate(before, now: now) {
                snapshots.append(before)
                continue
            }
            if clock().timeIntervalSince(started) < Self.timeLimit, let new = try? await fetch(team, now: now) {
                known[team.widgetKey] = new
                didLoad(new)
                snapshots.append(new)
            } else if var old = before {
                old.updateFailed = true
                snapshots.append(old)
            } else {
                snapshots.append(FavoriteSnapshot(failedFor: team, now: now))
            }
        }
        return snapshots
    }

    private func fetch(_ team: FavoriteTeam, now: Date) async throws -> FavoriteSnapshot {
        let games = try await schedule(team)
        var scoreboard: Game?
        // The CFL's schedule has its live scores already.
        if !team.sport.usesCFLSource, let playing = FavoriteCardGames(schedule: games, now: now).live {
            scoreboard = try? await scoreboardGame(playing.id, team.sport)
        }
        return FavoriteSnapshot(team: team, schedule: games, scoreboard: scoreboard, now: now)
    }
}

// MARK: - When

enum FavoriteTimeline {
    /// When to ask again. iOS may take longer.
    static func nextUpdate(for snapshots: [FavoriteSnapshot], now: Date) -> Date {
        var dates = [now.addingTimeInterval(FavoriteSnapshotLoader.goodFor)]
        for snapshot in snapshots {
            if snapshot.updateFailed || snapshot.live != nil {
                dates.append(now.addingTimeInterval(15 * 60))
            }
            if let next = snapshot.next, next.timeIsKnown {
                // Just after the start, or every quarter hour while it's late.
                dates.append(max(next.date.addingTimeInterval(3 * 60), now.addingTimeInterval(15 * 60)))
            }
        }
        return dates.min()!
    }

    /// The moments the words change on their own: midnight, a game's start, and what's known
    /// getting old. Two days of them, in case iOS doesn't let the widget update.
    static func moments(for snapshots: [FavoriteSnapshot], now: Date) -> [Date] {
        let end = now.addingTimeInterval(2 * 24 * 3600)
        var dates: Set<Date> = []
        var day = Calendar.current.startOfDay(for: now)
        while let midnight = Calendar.current.date(byAdding: .day, value: 1, to: day), midnight <= end {
            dates.insert(midnight)
            day = midnight
        }
        for snapshot in snapshots {
            if let next = snapshot.next, next.timeIsKnown {
                dates.insert(next.date)
                dates.insert(next.date.addingTimeInterval(FavoriteSnapshot.lateStart))
            }
            dates.insert(snapshot.fetched.addingTimeInterval(FavoriteWords.currentFor))
            if snapshot.live != nil { dates.insert(snapshot.fetched.addingTimeInterval(FavoriteWords.liveFor)) }
        }
        return [now] + dates.filter { $0 > now && $0 <= end }.sorted()
    }
}

// MARK: - What was found before

/// Kept by the widget itself, so it still has something to show with no connection.
enum FavoriteSnapshotStore {
    private static let key = "favoriteSnapshots1"

    static func read(from defaults: UserDefaults = .standard) -> [String: FavoriteSnapshot] {
        defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([String: FavoriteSnapshot].self, from: $0) } ?? [:]
    }

    /// Adds to what's there, since another widget may have saved meanwhile, and drops teams
    /// that are no longer favorites.
    static func save(_ snapshots: [String: FavoriteSnapshot], favorites: [FavoriteTeam],
                     to defaults: UserDefaults = .standard) {
        let kept = Set(favorites.map(\.widgetKey))
        let all = read(from: defaults).merging(snapshots) { $0.fetched > $1.fetched ? $0 : $1 }
        defaults.set(try? JSONEncoder().encode(all.filter { kept.contains($0.key) }), forKey: key)
    }
}
