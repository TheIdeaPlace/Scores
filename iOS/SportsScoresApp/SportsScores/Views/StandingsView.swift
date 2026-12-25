//
//  StandingsView.swift
//  SportsScores
//
//  Created on 1/4/26.
//

import SwiftUI
import UIKit

struct StandingsView: View {
    let sport: Sport
    @StateObject private var viewModel = StandingsViewModel()
    /// Kept here, so switching to Divisions and back doesn't ask ESPN again.
    @StateObject private var playoffPicture = PlayoffPictureViewModel()

    var body: some View {
        VStack(spacing: 0) {
            if StandingsMode.modes(for: sport).count > 1 {
                modePicker
            }
            if viewModel.mode == .playoffPicture {
                PlayoffPictureView(sport: sport, viewModel: playoffPicture)
            } else {
                content
            }
        }
        .task {
            await viewModel.fetchStandings(for: sport)
        }
        // Fetch the wild card race the first time it is asked for, not on load.
        .onChange(of: viewModel.mode) {
            // The playoff picture loads itself, and mustn't clear what the divisions said.
            guard sport.hasWildCardStandings else { return }
            viewModel.modeChanged()
            Task { await viewModel.loadWildCardIfNeeded(for: sport) }
        }
        .refreshable {
            await viewModel.refresh(for: sport)
            // With a list showing, nothing else would say so.
            if let error = viewModel.errorMessage, !viewModel.visibleGroups.isEmpty {
                UIAccessibility.post(notification: .announcement, argument: error)
            }
        }
    }

    private var modePicker: some View {
        Picker("Standings view", selection: $viewModel.mode) {
            ForEach(StandingsMode.modes(for: sport)) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .accessibilityLabel("Standings view")
        .accessibilityHint(StandingsMode.hint(for: sport))
    }

    private var emptyText: String {
        if viewModel.mode == .wildCard { return "No wild card standings available" }
        return sport.isSoccer
            ? "ESPN has no league table for \(sport.displayName) right now. A knockout competition doesn't have one."
            : "No standings available"
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading {
            ProgressView(viewModel.mode == .wildCard
                         ? "Loading wild card standings..."
                         : "Loading standings...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = viewModel.errorMessage, viewModel.visibleGroups.isEmpty {
            // A refresh that fails keeps what's showing, as the scores list does.
            ErrorStateView(message: error) {
                Task {
                    if viewModel.mode == .wildCard {
                        await viewModel.loadWildCardIfNeeded(for: sport)
                    } else {
                        await viewModel.fetchStandings(for: sport)
                    }
                }
            }
        } else if viewModel.visibleGroups.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 48))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
                Text(emptyText)
                    .font(.headline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                // It replaces the spinner with nothing else to land on, and it's the answer.
                if sport.isSoccer {
                    UIAccessibility.post(notification: .announcement, argument: emptyText)
                }
            }
        } else {
            StandingsTableView(standingsGroups: viewModel.visibleGroups,
                               sport: sport,
                               isWildCard: viewModel.mode == .wildCard)
        }
    }
}

#Preview {
    NavigationStack {
        StandingsView(sport: .mlb)
            .navigationTitle("MLB Standings")
    }
}
