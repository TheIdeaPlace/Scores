//
//  FavoriteWidgetViews.swift
//  SportsScores
//
//  What the widget draws. In the app target too, so the tests can draw it and read it back.
//
//  Each team is one VoiceOver element with a sentence for a label (FavoriteWords.spoken). The
//  text is as large as the person's setting: when that doesn't fit, less is shown, never a
//  piece of something. Nothing is told by color.
//

import SwiftUI

enum FavoritesContent: Equatable {
    /// `more` counts favorites past the ones asked about.
    case teams([FavoriteSnapshot], more: Int)
    case noFavorites
    case openApp
    case locked
    case loading

    var message: (title: String, detail: String, spoken: String)? {
        switch self {
        case .teams:
            return nil
        case .noFavorites:
            return ("No favorite teams", "Add teams in Team Hub.",
                    "No favorite teams yet. In Sports Scores, go to The Bench, open Team Hub, choose a team, and select Add to Favorites.")
        case .openApp:
            return ("Favorite teams", "Open Sports Scores once to show them.",
                    "Open Sports Scores once to show your favorite teams here.")
        case .locked:
            return ("Favorite teams", "Unlock to show them.", "Your favorite teams show here after you unlock.")
        case .loading:
            return ("Favorite teams", "Loading", "Loading your favorite teams.")
        }
    }
}

// MARK: - Several teams

/// The medium and large sizes: as many teams as fit, in the order they're in in Team Hub.
struct FavoriteTeamsView: View {
    let content: FavoritesContent
    let now: Date

    /// A way to lay the teams out.
    private struct Layout: Hashable {
        let count: Int
        let row: FavoriteTeamRow.Style
    }

    var body: some View {
        Group {
            if case .teams(let snapshots, let more) = content {
                let words = snapshots.map { FavoriteWords(snapshot: $0, now: now) }
                ViewThatFits(in: .vertical) {
                    ForEach(layouts(for: words.count), id: \.self) { layout in
                        list(words, layout: layout, more: more)
                    }
                }
            } else if let message = content.message {
                FavoritesMessage(message: message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func layouts(for teams: Int) -> [Layout] {
        (1...max(teams, 1)).reversed().flatMap { [Layout(count: $0, row: .full), Layout(count: $0, row: .brief)] }
            + [Layout(count: 1, row: .squeezed)]
    }

    /// With no room for all of them, a team that's playing comes before one that isn't.
    private func chosen(_ words: [FavoriteWords], count: Int) -> [FavoriteWords] {
        count >= words.count ? words : Array((words.filter(\.isPressing) + words.filter { !$0.isPressing }).prefix(count))
    }

    private func list(_ words: [FavoriteWords], layout: Layout, more: Int) -> some View {
        let shown = chosen(words, count: layout.count)
        let left = words.count - shown.count + more
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(shown, id: \.snapshot.team.widgetKey) { team in
                Link(destination: WidgetLink.url(for: team.snapshot.team)) {
                    FavoriteTeamRow(words: team, style: layout.row)
                }
                .accessibilityLabel(team.spoken)
            }
            // Each team says its own time, so this is only to look at.
            if layout.row != .squeezed, let live = shown.filter(\.hasLiveScore).min(by: { $0.snapshot.fetched < $1.snapshot.fetched }) {
                Text(live.asOf).font(.caption).accessibilityHidden(true)
            }
            if layout.row != .squeezed, left > 0 {
                Text("\(left) more in the app")
                    .font(.caption)
                    .accessibilityLabel("\(left) more favorite \(left == 1 ? "team" : "teams") in the app")
            }
        }
        .foregroundStyle(Color.primary)
    }
}

private struct FavoriteTeamRow: View {
    enum Style {
        /// Its last and next game.
        case full
        /// The one line that matters most.
        case brief
        /// The last resort at the largest text: the team's letters, and a line that shrinks to fit.
        case squeezed
    }

    let words: FavoriteWords
    let style: Style

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(style == .squeezed ? words.shortName : words.name).font(.subheadline.bold())
                .minimumScaleFactor(style == .squeezed ? 0.4 : 1)
            if style == .full {
                ForEach(words.lines, id: \.self) { Text($0).font(.footnote) }
                if let notUpdated = words.notUpdated { Text(notUpdated).font(.footnote) }
            } else {
                Text(words.line).font(.footnote).minimumScaleFactor(style == .squeezed ? 0.4 : 1)
            }
        }
        // `Color.primary`, because a link would draw plain `.primary` in its tint.
        .foregroundStyle(Color.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: style != .squeezed)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - One team

/// The small size.
struct FavoriteTeamView: View {
    let content: FavoritesContent
    let now: Date

    var body: some View {
        Group {
            if case .teams(let snapshots, _) = content, let snapshot = snapshots.first {
                let words = FavoriteWords(snapshot: snapshot, now: now)
                ViewThatFits(in: .vertical) {
                    team(words, name: words.name, lines: words.lines + extras(words))
                    team(words, name: words.name, lines: [words.line])
                    team(words, name: words.shortName, lines: [words.line])
                    team(words, name: words.shortName, lines: [words.line], squeezed: true)
                }
                // Any larger and there's no room for even one line.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words.spoken)
            } else if let message = content.message {
                FavoritesMessage(message: message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func extras(_ words: FavoriteWords) -> [String] {
        [words.hasLiveScore ? words.asOf : nil, words.hasLiveScore ? nil : words.notUpdated].compactMap { $0 }
    }

    @ViewBuilder
    private func team(_ words: FavoriteWords, name: String, lines: [String], squeezed: Bool = false) -> some View {
        let column = VStack(alignment: .leading, spacing: 2) {
            // Two lines at most, and smaller before a long word is split between them.
            Text(name).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.5)
            ForEach(lines, id: \.self) { Text($0).font(.footnote).minimumScaleFactor(squeezed ? 0.4 : 1) }
        }
        .foregroundStyle(Color.primary)
        if squeezed { column } else { column.fixedSize(horizontal: false, vertical: true) }
    }
}

/// The Lock Screen's rectangle: a name and two lines.
struct FavoriteTeamLockView: View {
    let content: FavoritesContent
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .teams(let snapshots, _) = content, let snapshot = snapshots.first {
                let words = FavoriteWords(snapshot: snapshot, now: now)
                // The sport after a college's name wouldn't fit. VoiceOver says it.
                Text(snapshot.team.displayName).font(.headline).lineLimit(1).minimumScaleFactor(0.5)
                ForEach(words.lines, id: \.self) { Text($0).font(.subheadline).lineLimit(1).minimumScaleFactor(0.6) }
            } else if let message = content.message {
                Text(message.title).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
                Text(message.detail).font(.subheadline).lineLimit(2).minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        if case .teams(let snapshots, _) = content, let snapshot = snapshots.first {
            return FavoriteWords(snapshot: snapshot, now: now).spoken
        }
        return content.message?.spoken ?? ""
    }
}

// MARK: - No teams

private struct FavoritesMessage: View {
    let message: (title: String, detail: String, spoken: String)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(message.title).font(.headline).minimumScaleFactor(0.5)
            Text(message.detail).font(.subheadline).minimumScaleFactor(0.5)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .foregroundStyle(Color.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message.spoken)
    }
}
