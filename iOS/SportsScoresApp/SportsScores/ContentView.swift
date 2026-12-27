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
    /// The team chosen in the widget, open over whatever the app was showing.
    @State private var widgetTeam: WidgetTeam?

    /// A favorite's own id is its team's, which another league can use too.
    private struct WidgetTeam: Identifiable {
        let favorite: FavoriteTeam
        var id: String { favorite.widgetKey }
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
                open(favorite)
            }
        }
        .sheet(item: $widgetTeam) { chosen in
            teamScreen(chosen.favorite) { widgetTeam = nil }
        }
    }
}

private extension ContentView {
    func teamScreen(_ favorite: FavoriteTeam, done: @escaping () -> Void) -> some View {
        NavigationStack {
            TeamHubDetailView(team: favorite.asTransactionTeam, sport: favorite.sport)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done", action: done)
                    }
                }
        }
    }

    /// SwiftUI won't open this screen's sheet while another is up, such as a news article: the
    /// article would come forward and the team only once it was closed. So then the team opens
    /// on top of it.
    func open(_ favorite: FavoriteTeam) {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        guard widgetTeam == nil, var top = root?.presentedViewController else {
            widgetTeam = WidgetTeam(favorite: favorite)
            return
        }
        while let above = top.presentedViewController { top = above }
        let screen = teamScreen(favorite) { [weak top] in top?.dismiss(animated: true) }
            .environmentObject(appSettings)
            .environmentObject(monitoring)
        top.present(UIHostingController(rootView: screen), animated: true)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppSettings())
        .environmentObject(MonitoringStore())
}
