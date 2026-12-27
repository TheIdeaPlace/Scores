//
//  LeagueWidgetViews.swift
//  SportsScores
//
//  What the League Scores widget draws: the league's name, an Update button, and as many games
//  as fit. In the app target too, so the tests can draw it and read it back.
//
//  Each game is one VoiceOver element with a sentence for a label (LeagueWords.spoken). The
//  text is as large as the person's setting, and larger text shows fewer games, never a piece
//  of one. Nothing is told by color.
//

import AppIntents
import SwiftUI

/// The Update button. iOS runs it in the widget and gets the widget new scores afterwards,
/// which, unlike the updates iOS gives a widget on its own, isn't limited to a few an hour.
struct UpdateScoresIntent: AppIntent {
    static let title: LocalizedStringResource = "Update Scores"
    /// It only means something in the widget, so it's kept out of Shortcuts.
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}

enum LeagueContent {
    case board(LeagueBoard)
    case failed
    case loading
}

struct LeagueScoresView: View {
    enum Size {
        case small, medium, large

        /// More than fit, so what fits is decided by the text and not by this.
        var mostGames: Int {
            switch self {
            case .small:  return 5
            case .medium: return 9
            case .large:  return LeagueBoard.mostGames
            }
        }
    }

    let league: Sport
    let content: LeagueContent
    let names: TeamNamePreference
    let now: Date
    let size: Size

    private enum Style { case oneLine, twoLines }

    var body: some View {
        Group {
            switch content {
            case .board(let board) where !board.games.isEmpty:
                let words = LeagueWords(board: board, now: now)
                if size == .small {
                    games(words, .twoLines)
                } else {
                    // The first asks for the width of its longest line. Too wide, and each
                    // game's status goes under it.
                    ViewThatFits(in: .horizontal) {
                        games(words, .oneLine)
                        games(words, .twoLines)
                    }
                }
            case .board(let board):
                let words = LeagueWords(board: board, now: now)
                message("No games in the next week.", caption: words.caption(showing: 0), spoken: words.spokenHeading(showing: 0))
            case .failed:
                message("Can't get scores right now.")
            case .loading:
                message("Loading scores.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Color.primary)
        // Any larger and there's no room under the heading for even one game.
        .dynamicTypeSize(...(size == .large ? DynamicTypeSize.accessibility5 : .accessibility2))
    }

    // MARK: Games

    private func games(_ words: LeagueWords, _ style: Style) -> some View {
        let most = min(words.board.games.count, size.mostGames)
        return ViewThatFits(in: .vertical) {
            ForEach((1...most).reversed(), id: \.self) { list(words, count: $0, style) }
            // The largest text can leave room for a game or for when it's from, not both.
            list(words, count: 1, style, captioned: false)
        }
    }

    private func list(_ words: LeagueWords, count: Int, _ style: Style, captioned: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            heading(caption: captioned ? words.caption(showing: count) : nil, spoken: words.spokenHeading(showing: count))
            ForEach(words.board.games.prefix(count)) { game in
                if size == .small {
                    // The small size opens one thing, wherever it's touched: the league.
                    row(words, game, style)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(words.spoken(game, names: names))
                } else {
                    Link(destination: WidgetLink.game(id: game.id, league).url) { row(words, game, style) }
                        .accessibilityLabel(words.spoken(game, names: names))
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ words: LeagueWords, _ game: Game, _ style: Style) -> some View {
        // `Color.primary`, because a link would draw plain `.primary` in its tint.
        let matchup = Text(words.matchup(game)).font(.footnote.bold()).foregroundStyle(Color.primary)
        let status = Text(words.status(game)).font(.footnote).foregroundStyle(Color.primary)
        switch style {
        case .oneLine:
            HStack(spacing: 0) {
                matchup.lineLimit(1)
                Spacer(minLength: 8)
                status.lineLimit(1)
            }
            .contentShape(Rectangle())
        case .twoLines:
            VStack(alignment: .leading, spacing: 0) {
                matchup.lineLimit(1).minimumScaleFactor(0.5)
                status.lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }

    // MARK: Heading

    private func heading(caption: String?, spoken: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                if let caption, size != .small {
                    ViewThatFits(in: .horizontal) {
                        beside(league.widgetTitle, caption)
                        beside(league.shortWidgetTitle, caption)
                        stacked(caption)
                    }
                } else {
                    stacked(caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isHeader)

            Button(intent: UpdateScoresIntent()) {
                Image(systemName: "arrow.clockwise").font(.footnote.bold()).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Update scores")
        }
        // Its own width doesn't count when choosing between one line a game and two.
        .frame(idealWidth: 0, maxWidth: .infinity)
    }

    private func beside(_ name: String, _ caption: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            title(name)
            Spacer(minLength: 0)
            Text(caption).font(.caption).lineLimit(1)
        }
    }

    private func stacked(_ caption: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(league.shortWidgetTitle)
                // A long name, such as "Champions League", would have to shrink too far.
                .dynamicTypeSize(...(league.shortWidgetTitle.count > 8 ? DynamicTypeSize.xxLarge : .accessibility5))
            if let caption {
                Text(caption).font(size == .small ? .caption2 : .caption).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.5)
    }

    // MARK: No games

    private func message(_ text: String, caption: String? = nil, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading(caption: caption, spoken: spoken ?? "\(league.widgetTitle) scores.")
            Text(text).font(.subheadline).minimumScaleFactor(0.5)
        }
    }
}
