//
//  PlayoffPictureView.swift
//  SportsScores
//
//  The NFL's playoff picture, the second choice in its Standings. Every heading is a VoiceOver
//  heading, so the Headings rotor goes from who's in to who's in the hunt to the matchups, and
//  each line is one element. Nothing has a fixed width or a line limit, so no text size cuts
//  anything off.
//

import SwiftUI
import UIKit

struct PlayoffPictureView: View {
    let sport: Sport
    @ObservedObject var viewModel: PlayoffPictureViewModel

    var body: some View {
        // A view that stays put, so going from loading to an error isn't an appearance that
        // starts the task again.
        ZStack { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task { await viewModel.load(for: sport) }
            // Focus is on the picker or on "Loading", which goes, so nothing else would say these.
            .onChange(of: announcement) { _, text in
                if let text { UIAccessibility.post(notification: .announcement, argument: text) }
            }
    }

    static let notStartedText = "The playoff picture starts once the first games of the regular season are final."
    static let refreshFailedText = "Couldn't refresh the playoff picture. This is the one last loaded."

    private var announcement: String? {
        switch viewModel.state {
        case .failed(let message): return message
        case .notStarted:          return Self.notStartedText
        case .loaded:              return viewModel.refreshFailed ? Self.refreshFailedText : nil
        case .loading:             return nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("Loading playoff picture...")
        case .failed(let message):
            // It scrolls, since the largest text doesn't fit a small phone.
            ScrollView {
                ErrorStateView(message: message) {
                    Task { await viewModel.retry(for: sport) }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
            }
        case .notStarted:
            ScrollView {
                Text(Self.notStartedText)
                    .font(.headline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
            }
            .refreshable { await viewModel.refresh(for: sport) }
        case .loaded(let picture):
            PlayoffPictureList(picture: picture, sport: sport,
                               notice: viewModel.refreshFailed ? Self.refreshFailedText : nil)
                .refreshable { await viewModel.refresh(for: sport) }
        }
    }
}

struct PlayoffPictureList: View {
    let picture: PlayoffPicture
    let sport: Sport
    var notice: String? = nil
    @EnvironmentObject private var appSettings: AppSettings

    var body: some View {
        List {
            if let notice {
                Text(notice)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(picture.sections) { section in
                Section {
                    switch section.rows {
                    case .teams(let teams):
                        ForEach(teams) { teamLink($0) }
                    case .matchups(let matchups):
                        ForEach(matchups) { matchup in
                            Text(matchup.text { $0.displayName })
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 4)
                                .accessibilityLabel(matchup.text { $0.voiceOverName(for: appSettings.teamNamePreference) })
                        }
                    }
                } header: {
                    Text(section.heading)
                        .font(.headline)
                        .foregroundColor(.primary)
                        .textCase(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        // Grouped, since a plain list keeps the heading at the top with the rows showing through
        // it, and at the largest text it would take up much of the screen.
        .listStyle(.grouped)
    }

    private func teamLink(_ team: PlayoffTeam) -> some View {
        let info = team.entry.team
        return NavigationLink(destination: TeamScheduleView(
            team: Game.Team(id: info.id, name: info.name, abbreviation: info.abbreviation,
                            displayName: info.displayName, score: nil, record: nil, logo: nil),
            sport: sport)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(team.title)
                    .font(.body)
                Text(team.detail)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(team.spoken(appSettings.teamNamePreference))
        }
        .accessibilityHint("Opens \(info.displayName) schedule")
    }
}
