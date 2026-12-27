//
//  SportsScoresApp.swift
//  SportsScores
//
//  Created on 1/4/26.
//

import SwiftUI

@main
struct SportsScoresApp: App {
    @StateObject private var appSettings = AppSettings()
    /// Live Scores' Monitoring section, for this run of the app only.
    @StateObject private var monitoring = MonitoringStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .barsAcrossTheTopAndBottom()
                .environmentObject(appSettings)
                .environmentObject(monitoring)
        }
        .onChange(of: scenePhase) { _, newPhase in
            AppLifecycle.handlePhaseChange(newPhase)
        }
    }
}

private extension View {
    /// Built with Xcode 27, iOS puts the bars' buttons down the side of a folding iPhone, where the
    /// Back button has no accessibility label. Across the top it's labelled with where it goes.
    @ViewBuilder
    func barsAcrossTheTopAndBottom() -> some View {
        if #available(iOS 27.1, *) {
            toolbarVerticalBehavior(.disabled)
        } else {
            self
        }
    }
}
