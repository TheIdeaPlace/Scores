//
//  WidgetLink.swift
//  SportsScores
//
//  The address behind a team, a game or a league in a widget. iOS hands it to the app, which
//  opens that.
//

import Foundation

extension FavoriteTeam {
    /// A team id alone isn't enough: 9 is the Packers and also the Warriors.
    var widgetKey: String { "\(sport.rawValue)-\(id)" }
}

enum WidgetLink: Equatable {
    case league(Sport)
    case game(id: String, Sport)

    static func url(for team: FavoriteTeam) -> URL { address("favorite", ["team": team.widgetKey]) }

    var url: URL {
        switch self {
        case .league(let league):       return Self.address("league", ["league": league.rawValue])
        case .game(let id, let league): return Self.address("game", ["league": league.rawValue, "id": id])
        }
    }

    /// The league or game an address is for. Nil for any other address.
    init?(_ url: URL) {
        guard let (host, values) = Self.parts(of: url), let league = values["league"].flatMap(Sport.init(rawValue:)),
              Sport.widgetLeagues.contains(league) else { return nil }
        switch (host, values["id"]) {
        case ("league", _):       self = .league(league)
        // It becomes part of the address ESPN is asked at.
        case ("game", let id?) where !id.isEmpty && id.allSatisfy({ $0.isASCII && $0.isNumber }): self = .game(id: id, league)
        default:                  return nil
        }
    }

    /// The favorite an address is for. Nil for any other address, or a team since removed.
    static func favorite(for url: URL, in favorites: [FavoriteTeam]) -> FavoriteTeam? {
        guard let (host, values) = parts(of: url), host == "favorite", let key = values["team"] else { return nil }
        return favorites.first { $0.widgetKey == key }
    }

    private static func address(_ host: String, _ values: KeyValuePairs<String, String>) -> URL {
        var parts = URLComponents()
        parts.scheme = "sportsscores"
        parts.host = host
        parts.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url!
    }

    private static func parts(of url: URL) -> (host: String, values: [String: String])? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "sportsscores", let host = parts.host else { return nil }
        return (host, Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first })
    }
}
