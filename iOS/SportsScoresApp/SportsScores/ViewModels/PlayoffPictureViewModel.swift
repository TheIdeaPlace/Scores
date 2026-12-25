//
//  PlayoffPictureViewModel.swift
//  SportsScores
//
//  The NFL's playoff picture, for its choice in Standings. Apart from StandingsViewModel, so
//  the divisions still loading or failing can't say anything over it.
//

import Foundation

@MainActor
final class PlayoffPictureViewModel: ObservableObject {
    enum State {
        /// Where it starts, so nothing can read as "no picture" before the first answer.
        case loading
        case loaded(PlayoffPicture)
        case notStarted
        case failed(String)
    }

    @Published private(set) var state: State = .loading
    /// A pull to refresh failed. The list stays, and this says it's the one last loaded.
    @Published private(set) var refreshFailed = false

    /// When the picture showing came.
    private var loadedAt: Date?
    /// How old it can get before coming back to the screen asks again.
    static let staleAfter: TimeInterval = 5 * 60
    /// Which load is the current one, so that one it has replaced changes nothing.
    private var latestLoad = 0
    private let apiService: ESPNAPIService

    init(apiService: ESPNAPIService = .shared) {
        self.apiService = apiService
    }

    static let failure = APIError.unavailable("the playoff picture")

    /// The view's task, which runs again on coming back from a team's schedule or from Divisions.
    /// A picture a few minutes old stays; an older one is asked for again and stays up meanwhile,
    /// so VoiceOver keeps its row. After a failure, asking again is for Retry.
    func load(for sport: Sport, now: Date = Date()) async {
        switch state {
        case .loading:
            await fetch(for: sport)
        case .loaded:
            if let loadedAt, now.timeIntervalSince(loadedAt) < Self.staleAfter { return }
            await fetch(for: sport)
        case .notStarted, .failed:
            return
        }
    }

    func retry(for sport: Sport) async {
        state = .loading
        await fetch(for: sport)
    }

    /// Pull to refresh asks ESPN again; what's showing stays while it does and if it fails.
    func refresh(for sport: Sport) async {
        await fetch(for: sport)
    }

    private func fetch(for sport: Sport) async {
        refreshFailed = false
        latestLoad += 1
        let load = latestLoad
        do {
            let outcome = try await apiService.fetchPlayoffPicture(for: sport)
            guard load == latestLoad else { return }
            switch outcome {
            case .picture(let picture):
                state = .loaded(picture)
                loadedAt = Date()
            case .notStarted:           state = .notStarted
            }
        } catch {
            guard load == latestLoad else { return }
            // Gone from the screen. If nothing had loaded, coming back asks for it.
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            if case .loaded = state {
                refreshFailed = true
            } else {
                state = .failed(Self.failure)
            }
        }
    }
}
