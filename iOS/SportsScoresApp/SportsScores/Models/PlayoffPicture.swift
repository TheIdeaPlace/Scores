//
//  PlayoffPicture.swift
//  SportsScores
//
//  The NFL's playoff race by conference, from the standings answer the Divisions view reads
//  (`/standings?level=3`): who's in now, who's in the hunt, the first round if the season ended
//  today, and who's out. Pure, so the tests can run it on real ESPN answers.
//
//  ESPN's `playoffSeed` ranks each conference 1 to 16 with the league's tiebreakers in it: the
//  four division leaders first, then everyone else. The app ranks nothing itself. A `clincher`
//  stat comes only once a team has clinched or is out, and its `description` says which in words.
//  tools/validate_espn.py checks all of this nightly, on this season and last.
//
//  Every line is words, with nothing left to a color, a dash or a line across the list.
//

import Foundation

/// What ESPN says is settled about a team.
enum ClinchStatus: Equatable {
    case bye, division, wildCard, playoffSpot, eliminated
    /// Wording the app doesn't know, kept as ESPN writes it.
    case other(String)

    /// From the clincher's `description`. Its letters ("z", "y", "x") won't do: they mean
    /// different things in different leagues (baseball's "x" is a division, the WNBA's a spot).
    init?(espn description: String?) {
        let text = (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch text.lowercased() {
        case "":                                  return nil
        case "clinched division and bye":         self = .bye
        case "clinched division":                 self = .division
        case "clinched wild card":                self = .wildCard
        case "clinched playoff berth":            self = .playoffSpot
        case "eliminated from playoff contention": self = .eliminated
        default:                                  self = .other(text)
        }
    }

    var words: String {
        switch self {
        case .bye:             return "clinched the division and the bye"
        case .division:        return "clinched the division"
        case .wildCard:        return "clinched a wild card spot"
        case .playoffSpot:     return "clinched a playoff spot"
        case .eliminated:      return "eliminated"
        case .other(let text): return text
        }
    }
}

/// One team's line. Selecting it opens the team's schedule.
struct PlayoffTeam: Identifiable {
    /// ESPN's rank in the conference, 1 to 16. The first seven are the seeds.
    let seed: Int
    let entry: StandingsEntry
    /// "AFC East leader", "Wild card", "1.5 games back of the 7 seed", "Eliminated".
    let status: String
    /// What's settled, when ESPN says so and `status` doesn't already.
    let clinch: String?

    var id: String { entry.team.id }
    var isIn: Bool { seed <= PlayoffPicture.spots }

    var detail: String {
        [status, clinch].compactMap { $0 }.joined(separator: ", ")
    }

    /// "1. Buffalo Bills, 12-2"
    var title: String { "\(seed). \(entry.team.displayName), \(entry.stats.record)" }

    /// "1 seed, Buffalo Bills, 12-2, AFC East leader, clinched the division". A team outside has
    /// no seed to say, since only seven are seeded.
    func spoken(_ names: TeamNamePreference) -> String {
        let team = "\(entry.team.voiceOverName(for: names)), \(entry.stats.record), \(detail)"
        return isIn ? "\(seed) seed, \(team)" : team
    }
}

/// A first-round game, or the bye when there's no visitor. The better seed is at home.
struct PlayoffMatchup: Identifiable {
    let away: PlayoffTeam?
    let home: PlayoffTeam

    var id: Int { home.seed }

    func text(_ name: (StandingsEntry.TeamInfo) -> String) -> String {
        guard let away else { return "First-round bye: \(home.seed) seed \(name(home.entry.team))" }
        return "\(away.seed) seed \(name(away.entry.team)) at \(home.seed) seed \(name(home.entry.team))"
    }
}

/// One heading of the list with what's under it.
struct PlayoffSection: Identifiable {
    enum Rows {
        case teams([PlayoffTeam])
        case matchups([PlayoffMatchup])
    }

    /// The conference and kind, not the heading: its count changes on a refresh, and a section
    /// that seemed new would take VoiceOver off its row.
    let id: String
    /// "AFC: In the hunt, 1 team"
    let heading: String
    let rows: Rows
}

struct PlayoffPicture {
    static let spots = 7
    static let divisionWinners = 4
    /// The regular season's length, after which nothing is "if the season ended today". If a
    /// game were ever cancelled, as one was in 2022, the headings would stay as they are in season.
    static let gamesInSeason = 17

    let sections: [PlayoffSection]

    /// What an answer comes to.
    enum Outcome {
        case picture(PlayoffPicture)
        /// ESPN has the teams and nobody has played, or only in the preseason.
        case notStarted
    }

    /// Throws when the answer can't give a picture that's right: a conference missing, or seeds
    /// that aren't four division leaders and three more. Saying so beats naming the wrong teams.
    static func read(_ root: APIStandingsGroup) throws -> Outcome {
        var conferences: [(name: String, teams: [RawTeam])] = []
        for group in DivisionStandings.groups(root) {
            let teams = group.entries.map { RawTeam(division: group.name, apiEntry: $0) }
            if let index = conferences.firstIndex(where: { $0.name == group.conference }) {
                conferences[index].teams += teams
            } else {
                conferences.append((group.conference, teams))
            }
        }
        guard conferences.count == 2 else { throw APIError.invalidResponse }
        let everyone = conferences.flatMap(\.teams)
        let standings = root.groupsWithEntries.map(\.standings)
        if standings.contains(where: { $0.seasonType == preseason }) || everyone.allSatisfy({ $0.games == 0 }) {
            return .notStarted
        }

        let isFinal = everyone.allSatisfy { $0.games >= gamesInSeason }
        let season = standings.compactMap(\.seasonDisplayName).first { !$0.isEmpty }
        return .picture(PlayoffPicture(sections: try conferences.flatMap { conference in
            try sections(for: shortName(conference.name), teams: conference.teams, isFinal: isFinal, season: season)
        }))
    }

    private static let preseason = 1

    // MARK: - One conference

    private struct RawTeam {
        let division: String
        let entry: StandingsEntry
        let seed: Int
        let clinch: ClinchStatus?

        init(division: String, apiEntry: DivisionStandings.Entry) {
            self.division = division
            entry = StandingsEntry(fromAPIEntry: apiEntry)
            seed = entry.stats.playoffSeed ?? 0
            clinch = ClinchStatus(espn: apiEntry.stats.first { $0.name == "clincher" }?.description)
        }

        var ties: Int { entry.stats.ties ?? 0 }
        var games: Int { entry.stats.wins + entry.stats.losses + ties }
        var percent: Double {
            games > 0 ? (Double(entry.stats.wins) + Double(ties) / 2) / Double(games) : 0
        }
    }

    private static func sections(for conference: String, teams: [RawTeam], isFinal: Bool,
                                 season: String?) throws -> [PlayoffSection] {
        let ranked = teams.sorted { $0.seed < $1.seed }
        let seeded = ranked.prefix(spots)
        guard seeded.map(\.seed) == Array(1...spots), ranked.dropFirst(spots).allSatisfy({ $0.seed > spots }),
              Set(seeded.prefix(divisionWinners).map(\.division)).count == divisionWinners
        else { throw APIError.invalidResponse }
        let last = seeded[spots - 1]

        let inNow = seeded.map { team -> PlayoffTeam in
            PlayoffTeam(seed: team.seed, entry: team.entry,
                        status: team.seed <= divisionWinners
                            ? "\(team.division) \(isFinal ? "winner" : "leader")" : "Wild card",
                        // Once it's over, being here says it.
                        clinch: isFinal ? nil : team.clinch?.words)
        }
        let outside = ranked.dropFirst(spots)
        let hunt: [PlayoffTeam] = isFinal ? [] : outside.filter { $0.clinch != .eliminated }.map { team in
            PlayoffTeam(seed: team.seed, entry: team.entry,
                        status: distance(of: team, from: last), clinch: team.clinch?.words)
        }
        let out: [PlayoffTeam] = outside.filter { isFinal || $0.clinch == .eliminated }.map { team in
            PlayoffTeam(seed: team.seed, entry: team.entry,
                        status: isFinal ? "Missed the playoffs" : "Eliminated", clinch: nil)
        }

        // Months later the finished season is still ESPN's answer, so it says which one it is.
        let over = "In the playoffs" + (season.map { ", \($0) season" } ?? "")
        var sections = [
            PlayoffSection(id: "\(conference) in",
                           heading: "\(conference): \(isFinal ? over : "In now"), \(count(inNow))",
                           rows: .teams(inNow))
        ]
        if !hunt.isEmpty {
            sections.append(PlayoffSection(id: "\(conference) hunt",
                                           heading: "\(conference): In the hunt, \(count(hunt))", rows: .teams(hunt)))
        }
        sections.append(PlayoffSection(
            id: "\(conference) first round",
            heading: "\(conference): \(isFinal ? "First round" : "If the season ended today")",
            rows: .matchups(firstRound(inNow))))
        if !out.isEmpty {
            sections.append(PlayoffSection(
                id: "\(conference) out",
                heading: "\(conference): \(isFinal ? "Missed the playoffs" : "Eliminated"), \(count(out))",
                rows: .teams(out)))
        }
        return sections
    }

    private static func count(_ teams: [PlayoffTeam]) -> String {
        "\(teams.count) \(teams.count == 1 ? "team" : "teams")"
    }

    /// The bye, then 7 at 2, 6 at 3 and 5 at 4.
    private static func firstRound(_ seeds: [PlayoffTeam]) -> [PlayoffMatchup] {
        [PlayoffMatchup(away: nil, home: seeds[0])]
            + (1...3).map { PlayoffMatchup(away: seeds[spots - $0], home: seeds[$0]) }
    }

    /// How far a team is behind the last team in. ESPN's games back in this answer counts from
    /// the division leader, so this one is worked out from the records, a tie counting half.
    private static func distance(of team: RawTeam, from last: RawTeam) -> String {
        let a = last.entry.stats, b = team.entry.stats
        let halves = (a.wins - b.wins) + (b.losses - a.losses)
        if halves > 0 {
            let games = halves % 2 == 0 ? "\(halves / 2)" : "\(halves / 2).5"
            return "\(halves == 1 ? "Half a game" : "\(games) \(halves == 2 ? "game" : "games")") back of the \(spots) seed"
        }
        // Level on games. Teams that have played different numbers can still differ, and 6-6 is
        // level with 7-7 without being the same record.
        if abs(team.percent - last.percent) > 0.0001 { return "Behind the \(spots) seed on win percentage" }
        return team.games == last.games && a.wins == b.wins
            ? "Same record as the \(spots) seed, behind on tiebreakers"
            : "Level with the \(spots) seed, behind on tiebreakers"
    }

    /// "American Football Conference" as "AFC", which is what its divisions are named by.
    private static func shortName(_ conference: String) -> String {
        switch conference {
        case "American Football Conference": return "AFC"
        case "National Football Conference": return "NFC"
        default:                             return conference
        }
    }
}
