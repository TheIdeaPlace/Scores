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

    /// Whether it's been asked for. The view's task runs again on coming back from a team's
    /// schedule, and reloading then would take VoiceOver off the row it was on. It doesn't ask
    /// again after a failure either, which is for Retry.
    private var asked = false
    /// Which load is the current one, so that one it has replaced changes nothing.
    private var latestLoad = 0
    private let apiService: ESPNAPIService

    init(apiService: ESPNAPIService = .shared) {
        self.apiService = apiService
    }

    static let failure = APIError.unavailable("the playoff picture")

    func load(for sport: Sport) async {
        guard !asked else { return }
        await retry(for: sport)
    }

    func retry(for sport: Sport) async {
        asked = true
        state = .loading
        await fetch(for: sport)
    }

    /// Pull to refresh asks ESPN again; what's showing stays while it does and if it fails.
    func refresh(for sport: Sport) async {
        asked = true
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
            case .picture(let picture): state = .loaded(picture)
            case .notStarted:           state = .notStarted
            }
        } catch {
            guard load == latestLoad else { return }
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                // Gone from the screen. If nothing had loaded, it's asked for on coming back.
                if case .loading = state { asked = false }
                return
            }
            if case .loaded = state {
                refreshFailed = true
            } else {
                state = .failed(Self.failure)
            }
        }
    }
}
