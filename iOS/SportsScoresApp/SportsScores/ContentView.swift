//
//  ContentView.swift
//  SportsScores
//
//  Root three-tab experience:
//    Tab 1 — Scores  (home page: sports list, live scores, soccer hub)
//    Tab 2 — The Bench (venue tours, spatial exploration tools)
//    Tab 3 — Settings
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var monitoring: MonitoringStore
    /// What was chosen in a widget, open over whatever the app was showing.
    @State private var widgetScreen: WidgetScreen?

    private enum WidgetScreen: Identifiable {
        case team(FavoriteTeam)
        case link(WidgetLink)

        /// A favorite's own id is its team's, which another league can use too.
        var id: String {
            switch self {
            case .team(let favorite): return favorite.widgetKey
            case .link(let link):     return link.url.absoluteString
            }
        }
    }

    var body: some View {
        TabView {
            SportSelectionView()
                .tabItem {
                    Label("Scores", systemImage: "sportscourt")
                }

            NavigationStack {
                TheBenchView()
            }
            .tabItem {
                Label("The Bench", systemImage: "waveform.and.mic")
            }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
        .onOpenURL { url in
            if let favorite = WidgetLink.favorite(for: url, in: appSettings.favoriteTeams) {
                open(.team(favorite))
            } else if let link = WidgetLink(url) {
                open(.link(link))
            }
        }
        .sheet(item: $widgetScreen) { chosen in
            view(for: chosen) { widgetScreen = nil }
        }
    }
}

private extension ContentView {
    private func view(for screen: WidgetScreen, done: @escaping () -> Void) -> some View {
        NavigationStack {
            Group {
                switch screen {
                case .team(let favorite):
                    TeamHubDetailView(team: favorite.asTransactionTeam, sport: favorite.sport)
                case .link(.league(let league)):
                    ScoresView(sport: league)
                case .link(.game(let id, let league)):
                    WidgetGameView(id: id, league: league)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: done)
                }
            }
        }
    }

    /// SwiftUI won't open this screen's sheet while another is up, such as a news article: the
    /// article would come forward and this only once it was closed. So then it opens on top.
    private func open(_ screen: WidgetScreen) {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        guard widgetScreen == nil, var top = root?.presentedViewController else {
            widgetScreen = screen
            return
        }
        while let above = top.presentedViewController { top = above }
        let shown = view(for: screen) { [weak top] in top?.dismiss(animated: true) }
            .environmentObject(appSettings)
            .environmentObject(monitoring)
        top.present(UIHostingController(rootView: shown), animated: true)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppSettings())
        .environmentObject(MonitoringStore())
}
