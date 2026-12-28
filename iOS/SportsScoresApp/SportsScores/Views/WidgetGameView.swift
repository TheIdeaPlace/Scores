//
//  WidgetGameView.swift
//  SportsScores
//
//  A game chosen in the League Scores widget. The widget gives only which game it is, so its
//  score is asked for here, and is newer than the widget's.
//

import SwiftUI

struct WidgetGameView: View {
    let id: String
    let league: Sport

    @State private var game: Game?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let game {
                GameDetailView(game: game, sport: league)
            } else if let errorMessage {
                ErrorStateView(message: errorMessage) { Task { await load() } }
            } else {
                ProgressView("Loading game...")
            }
        }
        .navigationTitle("Game Details")
        .navigationBarTitleDisplayMode(.inline)
        .task { if game == nil { await load() } }
    }

    private func load() async {
        do {
            if league.usesCFLSource {
                game = try await CFLAPIService.shared.fetchRound(index: nil).games.first { $0.id == id }
            } else {
                game = try await ESPNAPIService.shared.fetchScoreboardGame(id: id, sport: league)
            }
            if game == nil { errorMessage = "That game isn't on this week's list any more." }
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = APIError.unavailable("this game", source: league.usesCFLSource ? "The CFL" : "ESPN")
        }
    }
}
