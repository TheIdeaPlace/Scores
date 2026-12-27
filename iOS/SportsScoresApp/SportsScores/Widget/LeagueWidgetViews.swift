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
import UIKit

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

    @Environment(\.dynamicTypeSize) private var textSize
    /// Any larger and there's no room under the heading for even one game.
    private var largestText: DynamicTypeSize { size == .large ? .accessibility5 : .accessibility2 }

    private enum Style { case oneLine, twoLines }

    var body: some View {
        Group {
            switch content {
            case .board(let board) where !board.games.isEmpty:
                let words = LeagueWords(board: board, now: now)
                GeometryReader { area in
                    if size == .small {
                        games(words, .twoLines, height: area.size.height)
                    } else {
                        // The first asks for the width of its longest line. Too wide, and each
                        // game's status goes under it.
                        ViewThatFits(in: .horizontal) {
                            games(words, .oneLine, height: area.size.height)
                            games(words, .twoLines, height: area.size.height)
                        }
                    }
                }
            case .board(let board):
                message("No games in the next week.", LeagueWords(board: board, now: now))
            case .failed:
                message("Can't get scores right now.")
            case .loading:
                message("Loading scores.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Color.primary)
        .dynamicTypeSize(...largestText)
    }

    // MARK: Games

    /// How many games to try: as many as there'd be room for with no heading, then fewer.
    /// Trying every number there is took more memory than a widget has to spare.
    ///
    /// iOS draws a Home Screen widget's text no larger than `xxxLarge`, though `textSize` can
    /// be larger, so both sizes are tried.
    private func counts(_ words: LeagueWords, _ style: Style, height: CGFloat) -> [Int] {
        func most(at size: DynamicTypeSize) -> Int {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            let line = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits).lineHeight
            let row = line * (style == .oneLine ? 1 : 2) + Self.spacing
            return max(1, min(words.board.games.count, self.size.mostGames, Int(height / row)))
        }
        let text = min(textSize, largestText)
        let starts = [most(at: min(text, .xxxLarge)), most(at: text)]
        return Set(starts.flatMap { max(1, $0 - 4)...$0 } + [1]).sorted(by: >)
    }

    private static let spacing: CGFloat = 3

    private func games(_ words: LeagueWords, _ style: Style, height: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach(counts(words, style, height: height), id: \.self) { list(words, count: $0, style) }
            // The largest text can leave room for a game or for when it's from, not both.
            list(words, count: 1, style, captioned: false)
        }
    }

    private func list(_ words: LeagueWords, count: Int, _ style: Style, captioned: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            heading(words, showing: count, captioned: captioned)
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

    private func heading(_ words: LeagueWords? = nil, showing count: Int = 0, captioned: Bool = true) -> some View {
        let spoken = words?.spokenHeading(showing: count) ?? "\(league.widgetTitle) scores."
        return Group {
            if let words, captioned, size != .small {
                ViewThatFits(in: .horizontal) {
                    beside(league.widgetTitle, words.caption(showing: count), spoken)
                    beside(league.shortWidgetTitle, words.caption(showing: count), spoken)
                    stacked(words.shortCaption(showing: count), spoken)
                }
            } else {
                stacked(captioned ? words?.shortCaption(showing: count) : nil, spoken)
            }
        }
        // Its own width doesn't count when choosing between one line a game and two.
        .frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func beside(_ name: String, _ caption: String, _ spoken: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            title(name, spoken)
            // Whole, or the name would take half the line and leave it cut off.
            Text(caption).font(.caption).fixedSize().accessibilityHidden(true)
            update
        }
    }

    private func stacked(_ caption: String?, _ spoken: String) -> some View {
        // A long name, such as "Champions League", would have to shrink too far to fit larger.
        let isLong = league.shortWidgetTitle.count >= 8
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title(league.shortWidgetTitle, spoken).dynamicTypeSize(...(isLong ? DynamicTypeSize.large : .accessibility5))
                update
            }
            if let caption {
                Text(caption).font(size == .small ? .caption2 : .caption).lineLimit(1).minimumScaleFactor(0.5).accessibilityHidden(true)
            }
        }
    }

    /// The heading's words for VoiceOver are on the name, and say what the caption does and more.
    private func title(_ text: String, _ spoken: String) -> some View {
        Text(text).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isHeader)
    }

    private var update: some View {
        Button(intent: UpdateScoresIntent()) {
            // A larger area to touch than the arrow, without taking a game's room.
            Image(systemName: "arrow.clockwise").font(.footnote.bold())
                .padding(10).contentShape(Rectangle()).padding(-10)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Update scores")
    }

    // MARK: No games

    private func message(_ text: String, _ words: LeagueWords? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading(words)
            Text(text).font(.subheadline).minimumScaleFactor(0.5)
        }
    }
}
