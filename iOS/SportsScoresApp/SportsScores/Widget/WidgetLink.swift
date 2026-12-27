//
//  WidgetLink.swift
//  SportsScores
//
//  The address behind a team in the widget. iOS hands it to the app, which opens that team.
//

import Foundation

extension FavoriteTeam {
    /// A team id alone isn't enough: 9 is the Packers and also the Warriors.
    var widgetKey: String { "\(sport.rawValue)-\(id)" }
}

enum WidgetLink {
    static func url(for team: FavoriteTeam) -> URL {
        var parts = URLComponents()
        parts.scheme = "sportsscores"
        parts.host = "favorite"
        parts.queryItems = [URLQueryItem(name: "team", value: team.widgetKey)]
        return parts.url!
    }

    /// The favorite an address is for. Nil for any other address, or a team since removed.
    static func favorite(for url: URL, in favorites: [FavoriteTeam]) -> FavoriteTeam? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "sportsscores", parts.host == "favorite",
              let key = parts.queryItems?.first(where: { $0.name == "team" })?.value else { return nil }
        return favorites.first { $0.widgetKey == key }
    }
}
