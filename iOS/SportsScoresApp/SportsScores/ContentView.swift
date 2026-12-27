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
                widgetTeam = WidgetTeam(favorite: favorite)
            }
        }
        .sheet(item: $widgetTeam) { chosen in
            NavigationStack {
                TeamHubDetailView(team: chosen.favorite.asTransactionTeam, sport: chosen.favorite.sport)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { widgetTeam = nil }
                        }
                    }
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppSettings())
        .environmentObject(MonitoringStore())
}
